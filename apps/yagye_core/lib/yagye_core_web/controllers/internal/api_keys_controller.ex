defmodule YagyeCoreWeb.Controllers.Internal.ApiKeysController do
  @moduledoc """
  Internal endpoint for portal → Core API key provisioning.
  Uses service-token auth (X-Service-Token) — not merchant API key auth —
  so the portal can generate the first key for a merchant before they have any.
  """

  use YagyeCoreWeb, :controller

  alias YagyeCore.Merchants
  alias YagyeCore.Shared.Vault
  alias YagyeCoreWeb.Controllers.ApiKeys.ApiKeyJSON

  action_fallback(YagyeCoreWeb.FallbackController)

  def create(conn, %{"code" => merchant_code} = params) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         attrs = build_attrs(params, conn),
         {:ok, {api_key, raw_key, _event}} <- Merchants.issue_api_key(merchant.public_id, attrs) do
      conn
      |> put_status(201)
      |> json(ApiKeyJSON.data(api_key, raw_key))
    else
      {:error, :not_found} ->
        conn
        |> put_status(404)
        |> json(%{error: %{code: "not_found", message: "Merchant not found"}})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{error: %{code: "unprocessable", message: inspect(reason)}})
    end
  end

  def delete(conn, %{"code" => merchant_code, "key_id" => key_id} = params) do
    revoked_by = params["revoked_by"] || "portal"

    case Merchants.revoke_api_key(key_id, merchant_code, revoked_by) do
      {:ok, {api_key, _event}} ->
        conn
        |> put_status(200)
        |> json(ApiKeyJSON.data(api_key))

      {:error, :not_found} ->
        conn
        |> put_status(404)
        |> json(%{error: %{code: "not_found", message: "API key not found"}})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{error: %{code: "unprocessable", message: inspect(reason)}})
    end
  end

  def reveal(conn, %{"code" => merchant_code, "key_id" => key_id}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, api_key} <- Merchants.get_api_key(key_id, merchant.id),
         true <- api_key.kind == "secret" && is_nil(api_key.revoked_at),
         {:ok, raw_key} <- Vault.decrypt_api_key(api_key.secret_encrypted) do
      conn
      |> put_status(200)
      |> json(%{key: raw_key})
    else
      {:error, :not_found} ->
        conn
        |> put_status(404)
        |> json(%{error: %{code: "not_found", message: "API key not found"}})

      false ->
        conn
        |> put_status(422)
        |> json(%{
          error: %{code: "not_revealable", message: "Only active secret keys can be revealed"}
        })

      _ ->
        conn
        |> put_status(422)
        |> json(%{
          error: %{
            code: "decryption_failed",
            message:
              "Key cannot be revealed — it may have been created before reveal support was added"
          }
        })
    end
  end

  # Portal sends "test"/"sandbox"/"live"; Core stores "simulation"/"sandbox"/"live".
  defp portal_mode_to_core(mode) do
    case mode do
      "test" -> "simulation"
      "sandbox" -> "sandbox"
      "live" -> "live"
      _ -> "simulation"
    end
  end

  defp build_attrs(params, _conn) do
    %{
      mode: portal_mode_to_core(params["mode"]),
      kind: params["kind"] || "secret",
      label: params["label"] || "",
      scopes: params["scopes"] || [],
      expires_at: params["expires_at"],
      created_by: params["created_by"] || "portal"
    }
  end
end
