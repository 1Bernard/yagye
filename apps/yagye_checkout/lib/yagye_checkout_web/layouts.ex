defmodule YagyeCheckoutWeb.Layouts do
  use Phoenix.Component

  def checkout(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="UTF-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1.0" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>Yagye Pay</title>
        <link
          rel="stylesheet"
          href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Plus+Jakarta+Sans:wght@700;800&display=swap"
        />
        <script src="https://cdn.jsdelivr.net/npm/phoenix@1.8.12/priv/static/phoenix.min.js">
        </script>
        <script src="https://cdn.jsdelivr.net/npm/phoenix_live_view@1.2.11/priv/static/phoenix_live_view.min.js">
        </script>
        <script src="https://js.stripe.com/v3/"></script>
        <link rel="stylesheet" href="/assets/checkout.css" />
      </head>
      <body>
        {@inner_content}
        <script>
          var csrfToken = document.querySelector("meta[name='csrf-token']")
                            .getAttribute("content");

          // ── LiveView Hooks ───────────────────────────────────────────────
          var Hooks = {};

          // StripeCard hook: mounts Stripe Elements on a div that carries
          // data-stripe-pk. The server pushes "stripe_tokenize" to trigger
          // payment-method creation; the hook pushes "stripe_pm_ready" or
          // "stripe_error" back to the LiveView.
          Hooks.StripeCard = {
            _stripeReady: false,
            mounted: function() { this._setup(); },
            updated: function() { if (!this._stripeReady) this._setup(); },
            _setup: function() {
              var self = this;
              var pk = self.el.dataset.stripePk;
              if (!pk) return;
              function tryInit() {
                if (typeof Stripe === "undefined") { setTimeout(tryInit, 50); return; }
                if (self._stripeReady) return;
                self._stripeReady = true;
                self.stripe = Stripe(pk);
                var elements = self.stripe.elements();
                self.cardElement = elements.create("card", {
                  style: {
                    base: {
                      fontFamily: "Inter, system-ui, sans-serif",
                      fontSize: "14px",
                      color: "#111827",
                      "::placeholder": { color: "#9ca3af" }
                    },
                    invalid: { color: "#ef4444" }
                  }
                });
                self.cardElement.mount(self.el.querySelector("#stripe-card-element"));
                self.handleEvent("stripe_tokenize", function() {
                  self.stripe.createPaymentMethod({ type: "card", card: self.cardElement })
                    .then(function(result) {
                      if (result.error) {
                        self.pushEvent("stripe_error", { message: result.error.message });
                      } else {
                        self.pushEvent("stripe_pm_ready", { payment_method_id: result.paymentMethod.id });
                      }
                    });
                });
              }
              tryInit();
            }
          };

          // CyberSourceMicroform hook: mounts CyberSource Flex Microform v2 iframes for
          // secure card number and CVV entry. Reads captureContext JWT from data-capture-context.
          // Server pushes "cybersource_tokenize" to trigger token creation; hook pushes
          // "cybersource_pm_ready" or "cybersource_error" back to the LiveView.
          Hooks.CyberSourceMicroform = {
            mounted: function() {
              var ctx = this.el.dataset.captureContext;
              if (ctx) this._init(ctx);

              var self = this;
              this.handleEvent("cybersource_tokenize", function() {
                if (!self._microform) {
                  self.pushEvent("cybersource_error", { message: "Card form not ready. Please try again." });
                  return;
                }
                var expVal = document.getElementById("cs-card-expiry");
                var digits = expVal ? expVal.value.replace(/\D/g, "") : "";
                var mm = digits.slice(0, 2);
                var yy = digits.slice(2, 4);
                var year = yy.length === 2 ? "20" + yy : yy;

                self._microform.createToken({ expirationMonth: mm, expirationYear: year }, function(err, token) {
                  if (err) {
                    var msg = (err.details && err.details[0] && err.details[0].message) || err.message || "Card tokenization failed.";
                    self.pushEvent("cybersource_error", { message: msg });
                  } else {
                    self.pushEvent("cybersource_pm_ready", { transient_token: token });
                  }
                });
              });
            },

            _init: function(captureContext) {
              var self = this;
              try {
                // Decode the JWT payload to extract the dynamic clientLibrary URL and
                // integrity hash — CyberSource requires these to be loaded per-transaction.
                var parts = captureContext.split(".");
                var payload = JSON.parse(atob(parts[1].replace(/-/g, "+").replace(/_/g, "/")));
                var ctxData = payload.ctx && payload.ctx[0] && payload.ctx[0].data;
                var clientLibrary = ctxData && ctxData.clientLibrary;
                var clientLibraryIntegrity = ctxData && ctxData.clientLibraryIntegrity;

                if (!clientLibrary) {
                  console.error("[CyberSourceMicroform] missing clientLibrary in captureContext");
                  return;
                }

                var script = document.createElement("script");
                script.src = clientLibrary;
                script.type = "text/javascript";
                script.async = true;
                if (clientLibraryIntegrity) {
                  script.integrity = clientLibraryIntegrity;
                  script.crossOrigin = "anonymous";
                }
                script.onload = function() {
                  try {
                    var styles = {
                      input: { "font-family": "Inter, system-ui, sans-serif", "font-size": "14px", "color": "#111827" },
                      ":focus": { "color": "#111827" },
                      "::placeholder": { "color": "#9ca3af" }
                    };
                    var flex = new Flex(captureContext);
                    self._microform = flex.microform({ styles: styles });

                    var numberField = self._microform.createField("number", { placeholder: "0000 0000 0000 0000" });
                    var cvvField = self._microform.createField("securityCode", { placeholder: "•••" });

                    var numEl = document.getElementById("cs-number-container");
                    var cvvEl = document.getElementById("cs-cvv-container");
                    if (numEl) numberField.load(numEl);
                    if (cvvEl) cvvField.load(cvvEl);
                  } catch(e) {
                    console.error("[CyberSourceMicroform] init error", e);
                  }
                };
                script.onerror = function() {
                  console.error("[CyberSourceMicroform] failed to load clientLibrary:", clientLibrary);
                };
                document.head.appendChild(script);
              } catch(e) {
                console.error("[CyberSourceMicroform] JWT decode error", e);
              }
            }
          };

          var liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
            params: { _csrf_token: csrfToken },
            hooks: Hooks
          });
          liveSocket.connect();
          window.liveSocket = liveSocket;

          // ── Confetti ─────────────────────────────────────────────────────
          function launchConfetti() {
            var canvas = document.createElement("canvas");
            canvas.style.cssText = "position:fixed;inset:0;width:100%;height:100%;pointer-events:none;z-index:9999";
            document.body.appendChild(canvas);
            var ctx = canvas.getContext("2d");
            canvas.width  = window.innerWidth;
            canvas.height = window.innerHeight;

            var colors = ["#3D47F5","#059669","#F59E0B","#EC4899","#10B981","#A78BFA","#FFFFFF"];
            var pieces = [];
            for (var i = 0; i < 140; i++) {
              pieces.push({
                x: Math.random() * canvas.width,
                y: -10 - Math.random() * 250,
                w: 7 + Math.random() * 7,
                h: 4 + Math.random() * 4,
                color: colors[Math.floor(Math.random() * colors.length)],
                vx: (Math.random() - 0.5) * 4,
                vy: 2.5 + Math.random() * 4,
                angle: Math.random() * Math.PI * 2,
                va: (Math.random() - 0.5) * 0.18
              });
            }

            var end = Date.now() + 3200;
            function draw() {
              ctx.clearRect(0, 0, canvas.width, canvas.height);
              var now = Date.now();
              var remaining = Math.max(0, end - now);
              pieces.forEach(function(p) {
                p.x += p.vx; p.y += p.vy; p.vy += 0.09; p.angle += p.va;
                ctx.save();
                ctx.globalAlpha = remaining < 700 ? remaining / 700 : 1;
                ctx.translate(p.x, p.y);
                ctx.rotate(p.angle);
                ctx.fillStyle = p.color;
                ctx.fillRect(-p.w/2, -p.h/2, p.w, p.h);
                ctx.restore();
              });
              if (now < end) { requestAnimationFrame(draw); } else { canvas.remove(); }
            }
            requestAnimationFrame(draw);
          }

          window.addEventListener("phx:confetti", launchConfetti);
          window.addEventListener("phx:redirect_to", function(e) {
            window.location.href = e.detail.url;
          });
        </script>
      </body>
    </html>
    """
  end
end
