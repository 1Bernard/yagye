# Allow the marketing site (yagye_web) to POST to public endpoints from the browser.
# Only the /leads path is exposed — authenticated portal routes are not affected.
# WEB_ORIGINS is a comma-separated list of allowed origins; set it per environment.
#   dev default: http://localhost:3001 (nginx-served Astro site)
#   staging/prod: set to the real web domain(s)
allowed_origins = ENV.fetch("WEB_ORIGINS", "http://localhost:3001").split(",").map(&:strip)

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins(*allowed_origins)
    resource "/leads",
      headers: :any,
      methods: %i[post options]
  end
end
