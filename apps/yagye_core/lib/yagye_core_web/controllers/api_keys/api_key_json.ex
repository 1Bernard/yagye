defmodule YagyeCoreWeb.Controllers.ApiKeys.ApiKeyJSON do
  @moduledoc false

  alias YagyeCore.Merchants.Schemas.ApiKey

  # Core stores :simulation/:sandbox/:live; portal uses "test"/"sandbox"/"live".
  # :simulation → "test" keeps backward compat for external merchants.
  # :sandbox passes through so the portal can distinguish it from simulation.
  defp core_mode_to_portal(:simulation), do: "test"
  defp core_mode_to_portal(mode), do: to_string(mode)

  # raw_key is present ONLY on creation — shown once and never stored.
  def data(%ApiKey{} = k, raw_key \\ nil) do
    base = %{
      id: k.public_id,
      object: "api_key",
      kind: k.kind,
      mode: core_mode_to_portal(k.mode),
      label: k.label || "",
      key_prefix: k.key_prefix,
      scopes: k.scopes,
      created_by: k.created_by,
      expires_at: k.expires_at,
      revoked_at: k.revoked_at,
      inserted_at: k.inserted_at
    }

    if raw_key, do: Map.put(base, :key, raw_key), else: base
  end
end
