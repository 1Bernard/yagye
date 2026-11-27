defmodule YagyeCoreWeb.Controllers.Internal.MerchantRegistrationsController do
  @moduledoc false
  use YagyeCoreWeb, :controller

  alias YagyeCore.Merchants
  alias YagyeCoreWeb.Response

  action_fallback YagyeCoreWeb.FallbackController

  @country_currencies %{
    "GH" => "GHS",
    "NG" => "NGN",
    "KE" => "KES",
    "UG" => "UGX",
    "TZ" => "TZS",
    "ZA" => "ZAR",
    "CI" => "XOF",
    "SN" => "XOF",
    "GN" => "GNF",
    "CM" => "XAF",
    "RW" => "RWF"
  }

  def create(conn, params) do
    country = String.upcase(params["country"] || "GH")
    currency = Map.get(@country_currencies, country, "GHS")
    name = params["business_name"] || params["legal_name"] || ""

    with {:ok, {merchant, _event}} <-
           Merchants.create_merchant(%{
             legal_name: name,
             trading_name: name,
             country: country,
             default_currency: currency,
             metadata: %{
               "signup_source" => "self_service",
               "owner_email" => params["owner_email"] || ""
             }
           }),
         {:ok, {secret_key, secret_raw, _event}} <-
           Merchants.issue_api_key(merchant.public_id, %{
             mode: "simulation",
             kind: "secret",
             label: "Default test key",
             scopes: ["*"],
             created_by: "self_service_signup"
           }),
         {:ok, {pub_key, pub_raw, _event}} <-
           Merchants.issue_api_key(merchant.public_id, %{
             mode: "simulation",
             kind: "publishable",
             label: "Default publishable key",
             scopes: [],
             created_by: "self_service_signup"
           }) do
      Response.ok(conn, %{
        object: "merchant_registration",
        merchant_code: merchant.public_id,
        merchant_name: merchant.trading_name,
        secret_key: secret_raw,
        secret_key_id: secret_key.public_id,
        publishable_key: pub_raw,
        publishable_key_id: pub_key.public_id
      })
    end
  end
end
