defmodule YagyeCore.Providers do
  @moduledoc false

  import Ecto.Query

  require Logger

  alias YagyeCore.Payments.Adapters.CyberSourceAdapter
  alias YagyeCore.Providers.Schemas.{MerchantProviderConnection, Provider, ProviderCredential}
  alias YagyeCore.Repo
  alias YagyeCore.Routing
  alias YagyeCore.Shared.{SecretsManager, Vault}

  @simulator_code "simulator"

  # Maps the normalised MoMo network value (from payment.metadata["network"]) to the
  # provider code that holds the per-MNO simulation credential and settlement file.
  # Kept in sync with normalise_network/1 in Payments.
  @sim_network_providers %{
    "MTN" => "mtn_momo_gh",
    "TELECEL" => "telecel_cash_gh",
    "VODAFONE" => "telecel_cash_gh",
    "AIRTELTIGO" => "airteltigo_money_gh"
  }

  # ── Public API ───────────────────────────────────────────────────────────────

  # Returns the webhook_secret for a given provider code. The secret is stored
  # in the provider's platform-level simulation credential encrypted_payload.
  def get_webhook_secret(provider_code) do
    with {:ok, provider} <- fetch_provider_by_code(provider_code),
         {:ok, credential_map} <- fetch_platform_credential(provider.id, "simulation") do
      case credential_map["webhook_secret"] do
        nil -> {:error, :no_webhook_secret}
        secret -> {:ok, secret}
      end
    end
  end

  # For sandbox/live payments we try routing rules first, then fall back to static
  # priority ordering from merchant_provider_connections.
  #
  # Routing rules are evaluated using payment attributes (method, currency, amount).
  # When a rule matches, it returns a specific provider_id plus which rule and
  # configuration drove the decision — stored on the payment attempt for audit.
  #
  # Static fallback: lowest-priority active connection for this merchant + mode.
  # This is the pre-orchestration behaviour and remains correct for merchants with
  # no published routing configuration.
  #
  # Return: {:ok, {provider, credential_map, routing_meta}}
  # routing_meta = %{source: :rule, rule_id: id, configuration_id: config_id}
  #              | %{source: :static}
  #
  # Simulation mode: routes to the per-MNO provider (mtn_momo_gh, telecel_cash_gh,
  # airteltigo_money_gh) based on payment.metadata["network"], falling back to the
  # generic "simulator" provider for non-momo or unknown network payments.
  # The provider.id stored on the PaymentAttempt is the real MNO provider UUID so
  # settlement batches and reconciliation runs are scoped per MNO — but the struct's
  # code is overridden to "simulator" so ProviderAdapter still dispatches to
  # SimulatorAdapter instead of each MNO's (not-yet-built) production adapter.
  def get_provider_for_payment(%{mode: "simulation"} = payment, _excluded) do
    network = get_in(payment.metadata || %{}, ["network"])
    code = Map.get(@sim_network_providers, network && String.upcase(network), @simulator_code)
    resolve_sim_provider(code)
  end

  def get_provider_for_payment(%{mode: mode, merchant_id: merchant_id} = payment, excluded)
      when mode in ["sandbox", "live"] do
    attrs = routing_attrs_for(payment)
    currency = Map.get(payment, :currency) || Map.get(payment, "currency")

    case Routing.evaluate(merchant_id, mode, attrs, excluded) do
      {:ok, {provider_id, rule_id, config_id}} ->
        Logger.info("[routing] rule_match merchant=#{merchant_id} rule=#{rule_id}")

        with {:ok, provider} <- fetch_provider_by_id(provider_id),
             :ok <- check_currency_support(provider, currency),
             {:ok, {credential_map, cred_source}} <-
               fetch_credential(provider_id, merchant_id, mode) do
          meta = %{
            source: :rule,
            rule_id: rule_id,
            configuration_id: config_id,
            credential_source: cred_source
          }

          {:ok, {provider, credential_map, meta}}
        else
          {:error, :currency_not_supported} ->
            Logger.warning(
              "[routing] currency_mismatch provider=#{provider_id} currency=#{currency} falling back to static"
            )

            static_priority_provider(merchant_id, mode, currency, excluded)

          err ->
            err
        end

      {:error, reason} when reason in [:no_matching_rule, :rule_has_no_actions] ->
        Logger.debug(
          "[routing] no_rule_match merchant=#{merchant_id} reason=#{reason} using static priority"
        )

        static_priority_provider(merchant_id, mode, currency, excluded)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp static_priority_provider(merchant_id, mode, currency, excluded) do
    query =
      from(c in MerchantProviderConnection,
        where:
          c.merchant_id == ^merchant_id and
            c.mode == ^mode and
            c.status == "active",
        order_by: [asc: c.priority],
        preload: [:provider]
      )

    query =
      if excluded == [] do
        query
      else
        where(query, [c], c.provider_id not in ^excluded)
      end

    conn = Repo.all(query) |> Enum.find(fn c -> currency_supported?(c.provider, currency) end)

    case conn do
      nil ->
        {:error, {:no_provider_for_mode, mode}}

      conn ->
        with {:ok, {credential_map, cred_source}} <-
               fetch_credential(conn.provider_id, merchant_id, mode) do
          {:ok,
           {conn.provider, credential_map, %{source: :static, credential_source: cred_source}}}
        end
    end
  end

  # Providers without `settlement_currencies` in capabilities are assumed GHS-only
  # (all pre-existing native rails settle in GHS). Stripe explicitly sets ["USD"].
  defp currency_supported?(provider, currency) do
    supported = Map.get(provider.capabilities || %{}, "settlement_currencies", ["GHS"])
    currency in supported
  end

  defp check_currency_support(provider, currency) do
    if currency_supported?(provider, currency), do: :ok, else: {:error, :currency_not_supported}
  end

  defp routing_attrs_for(%{method: method, currency: currency, amount: amount} = payment) do
    %{
      method: method,
      currency: currency,
      # amount supports simple comparisons (eq/gt/gte/lt/lte)
      # amount_min/amount_max support range conditions: both are set to the payment
      # amount so a rule can check "amount >= X AND amount <= Y" using two conditions.
      amount: amount,
      amount_min: amount,
      amount_max: amount,
      # network is the mobile money network determined from the customer's MSISDN prefix
      # (e.g. "MTN", "TELECEL", "AIRTELTIGO"). Present when the customer has entered
      # their number; nil for non-momo methods or when MSISDN is not yet known.
      network: get_in(payment.metadata || %{}, ["network"]),
      # risk_score is populated synchronously before dispatch when risk_ml_enabled is true,
      # and asynchronously otherwise (nil at routing time in async mode).
      # Converted to float so Routing.apply_operator numeric guards (is_number) match.
      risk_score: Map.get(payment, :risk_score) && Decimal.to_float(Map.get(payment, :risk_score))
    }
  end

  defp routing_attrs_for(_payment), do: %{}

  # Fetches the decrypted credential for a specific provider. Used by
  # PaymentStatusCheckWorker to re-auth with the exact same provider that
  # handled the original attempt, bypassing routing evaluation.
  def fetch_credential_for_status_check(provider_id, merchant_id, mode) do
    case fetch_credential(provider_id, merchant_id, mode) do
      {:ok, {credential_map, _source}} -> {:ok, credential_map}
      error -> error
    end
  end

  def get_simulation_credential do
    with {:ok, provider} <- fetch_provider_by_code(@simulator_code) do
      fetch_platform_credential(provider.id, "simulation")
    end
  end

  # ── Merchant provider connection management ──────────────────────────────────

  def get_provider_by_code(code), do: fetch_provider_by_code(code)

  # Returns a map of method => %{code, public_key} describing which PSP will handle
  # each checkout payment method for this merchant in the given mode. Used by the
  # checkout session response so the checkout UI can conditionally load PSP SDKs
  # (e.g. Stripe.js for card entry when Stripe is the card provider).
  # Only card, mobile_money, and bank_transfer are resolved.
  # Simulation mode always routes to the simulator — public_key will be nil.
  def resolve_checkout_psp_context(merchant_id, mode, currency \\ "GHS") do
    methods = [
      {"card", %{}},
      {"mobile_money", %{"network" => "MTN"}},
      {"bank_transfer", %{}}
    ]

    Enum.reduce(methods, %{}, fn {method, meta}, acc ->
      fake_payment = %{
        mode: mode,
        merchant_id: merchant_id,
        method: method,
        currency: currency,
        amount: 100,
        metadata: meta
      }

      case get_provider_for_payment(fake_payment, []) do
        {:ok, {provider, credential_map, _routing_meta}} ->
          Map.put(acc, method, %{
            "code" => provider.code,
            "public_key" => credential_map["api_key"]
          })

        _ ->
          acc
      end
    end)
  end

  # Creates a CyberSource Flex Microform session for a merchant's card PSP and
  # returns the captureContext JWT needed to initialise the inline card iframe.
  # Returns {:ok, capture_context_jwt} or {:error, reason}.
  def create_card_capture_context(merchant_id, mode, origins) do
    fake_payment = %{
      mode: mode,
      merchant_id: merchant_id,
      method: "card",
      currency: "GHS",
      amount: 100,
      metadata: %{}
    }

    with {:ok, {provider, credential, _}} <- get_provider_for_payment(fake_payment, []),
         true <- provider.code == "cybersource" or {:error, :not_cybersource},
         {:ok, capture_context} <-
           CyberSourceAdapter.create_flex_session(credential, origins) do
      {:ok, capture_context}
    else
      {:error, :not_cybersource} -> {:error, :provider_not_cybersource}
      error -> error
    end
  end

  def list_merchant_connections(merchant_id, mode \\ nil) do
    query =
      from(c in MerchantProviderConnection,
        where: c.merchant_id == ^merchant_id,
        order_by: [asc: c.priority, asc: c.inserted_at],
        preload: [:provider]
      )

    query =
      if mode do
        where(query, [c], c.mode == ^mode)
      else
        query
      end

    {:ok, Repo.all(query)}
  end

  def create_merchant_connection(merchant_id, provider_id, attrs) do
    mode = attrs[:mode] || attrs["mode"]

    result =
      %MerchantProviderConnection{}
      |> MerchantProviderConnection.changeset(
        Map.merge(attrs, %{merchant_id: merchant_id, provider_id: provider_id})
      )
      |> Repo.insert(on_conflict: :nothing, conflict_target: [:merchant_id, :provider_id, :mode])

    case result do
      {:ok, _} ->
        conn =
          Repo.get_by!(MerchantProviderConnection,
            merchant_id: merchant_id,
            provider_id: provider_id,
            mode: mode
          )

        {:ok, Repo.preload(conn, :provider)}

      {:error, _} = err ->
        err
    end
  end

  def update_merchant_connection(connection_id, attrs) do
    conn =
      try do
        Repo.get(MerchantProviderConnection, connection_id)
      rescue
        Ecto.Query.CastError -> nil
      end

    case conn do
      nil ->
        {:error, :not_found}

      conn ->
        conn
        |> MerchantProviderConnection.update_changeset(attrs)
        |> Repo.update()
        |> case do
          {:ok, updated} -> {:ok, Repo.preload(updated, :provider)}
          err -> err
        end
    end
  end

  def deactivate_merchant_connection(connection_id) do
    update_merchant_connection(connection_id, %{status: "disabled"})
  end

  def store_merchant_credential(provider_id, merchant_id, mode, credential_map) do
    {base_url, payload} =
      case Map.pop(credential_map, "base_url") do
        {nil, map} -> {Map.get(credential_map, :base_url, ""), Map.delete(map, :base_url)}
        {url, map} -> {url, map}
      end

    encrypted = Vault.encrypt_map(payload)

    %ProviderCredential{}
    |> ProviderCredential.changeset(%{
      provider_id: provider_id,
      merchant_id: merchant_id,
      mode: mode,
      base_url: base_url,
      encrypted_payload: encrypted,
      active: true
    })
    |> Repo.insert(
      on_conflict: {:replace, [:encrypted_payload, :base_url, :active, :updated_at]},
      conflict_target: [:provider_id, :merchant_id, :mode]
    )
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  # Resolves the simulation provider + credential for the given code.
  # Falls back to the generic simulator when the MNO provider is not yet seeded
  # or its simulation credential is missing (e.g. fresh dev environment).
  defp resolve_sim_provider(code) do
    result =
      with {:ok, provider} <- fetch_provider_by_code(code),
           {:ok, credential_map} <- fetch_platform_credential(provider.id, "simulation") do
        # Keep provider.id as the MNO UUID for correct PaymentAttempt scoping.
        # Override code → "simulator" so ProviderAdapter dispatches SimulatorAdapter.
        # Override adapter_module → SimulatorAdapter so for_provider dispatches correctly
        # in simulation mode, even for providers like MTN that have a real adapter in the DB.
        # Preserving the real code (mtn_momo_gh etc.) means outbox events and ML scoring
        # see the actual MNO provider, not the generic "simulator" fallback.
        sim_adapter = "YagyeCore.Payments.Adapters.SimulatorAdapter"
        {:ok, {%{provider | adapter_module: sim_adapter}, credential_map, %{source: :static}}}
      end

    case result do
      {:ok, _} = ok ->
        ok

      {:error, _} when code != @simulator_code ->
        Logger.warning(
          "[providers] sim provider missing for code=#{code}, falling back to simulator"
        )

        resolve_sim_provider(@simulator_code)

      error ->
        error
    end
  end

  defp fetch_provider_by_code(code) do
    case Repo.get_by(Provider, code: code, active: true) do
      nil -> {:error, :no_provider}
      provider -> {:ok, provider}
    end
  end

  def get_provider(id) do
    case Repo.get(Provider, id) do
      nil -> {:error, :no_provider}
      provider -> {:ok, provider}
    end
  end

  # Returns the decrypted platform-level credential for an external PSP at a specific mode.
  # Used by BankDispatchWorker for Paystack bank disbursements.
  def fetch_credential_for_psp(provider_code, mode) do
    with {:ok, provider} <- fetch_provider_by_code(provider_code) do
      fetch_credential(provider.id, nil, mode)
    end
  end

  # Returns the decrypted merchant-level credential for an external PSP.
  # Used by the provider webhook controller to verify inbound signatures.
  def get_merchant_credential_for_psp(provider_code, merchant_id) do
    with {:ok, provider} <- fetch_provider_by_code(provider_code) do
      # Try live mode first (production webhooks), fall back to sandbox.
      case fetch_credential(provider.id, merchant_id, "live") do
        {:ok, _} = ok -> ok
        _ -> fetch_credential(provider.id, merchant_id, "sandbox")
      end
    end
  end

  # Like get_merchant_credential_for_psp/2 but also returns the matched mode.
  # Used by inbound webhook handlers to tag webhook_events with the correct mode.
  def get_merchant_credential_for_psp_with_mode(provider_code, merchant_id) do
    with {:ok, provider} <- fetch_provider_by_code(provider_code) do
      resolve_credential_with_mode(provider.id, merchant_id)
    end
  end

  defp resolve_credential_with_mode(provider_id, merchant_id) do
    case fetch_credential(provider_id, merchant_id, "live") do
      {:ok, cred} -> {:ok, "live", cred}
      _ -> resolve_sandbox_credential(provider_id, merchant_id)
    end
  end

  defp resolve_sandbox_credential(provider_id, merchant_id) do
    case fetch_credential(provider_id, merchant_id, "sandbox") do
      {:ok, cred} -> {:ok, "sandbox", cred}
      err -> err
    end
  end

  defp fetch_provider_by_id(id) do
    case Repo.get(Provider, id) do
      nil -> {:error, :no_provider}
      provider -> {:ok, provider}
    end
  end

  # Fetch platform-level credential (merchant_id IS NULL). Used for simulator and
  # native-rail platform keys where no merchant scope is needed.
  # Returns {:ok, {credential_map, credential_source}} where credential_source is
  # "platform" (Yagye's own PSP account, Yagye is responsible for settlement) or
  # "merchant" (merchant's own PSP account, PSP settles directly to merchant).
  defp fetch_credential(provider_id, nil, mode) do
    credential =
      from(c in ProviderCredential,
        where:
          c.provider_id == ^provider_id and
            c.mode == ^mode and
            c.active == true and
            is_nil(c.merchant_id),
        limit: 1
      )
      |> Repo.one()

    case credential do
      nil ->
        {:error, :no_credential}

      cred ->
        with {:ok, map} <- decrypt_credential(cred) do
          {:ok, {map, "platform"}}
        end
    end
  end

  # Fetch merchant-level credential first; fall back to platform-level (merchant_id IS NULL).
  defp fetch_credential(provider_id, merchant_id, mode) do
    credential =
      from(c in ProviderCredential,
        where:
          c.provider_id == ^provider_id and
            c.mode == ^mode and
            c.active == true and
            (c.merchant_id == ^merchant_id or is_nil(c.merchant_id)),
        order_by: [desc_nulls_last: c.merchant_id],
        limit: 1
      )
      |> Repo.one()

    case credential do
      nil ->
        {:error, :no_credential}

      cred ->
        source = if is_nil(cred.merchant_id), do: "platform", else: "merchant"

        with {:ok, map} <- decrypt_credential(cred) do
          {:ok, {map, source}}
        end
    end
  end

  defp fetch_platform_credential(provider_id, mode) do
    credential =
      from(c in ProviderCredential,
        where:
          c.provider_id == ^provider_id and
            is_nil(c.merchant_id) and
            c.mode == ^mode and
            c.active == true
      )
      |> Repo.one()

    case credential do
      nil -> {:error, :no_credential}
      cred -> decrypt_credential(cred)
    end
  end

  defp decrypt_credential(%ProviderCredential{secret_name: name, base_url: base_url})
       when is_binary(name) do
    case SecretsManager.get_secret(name) do
      {:ok, map} -> {:ok, Map.put(map, "base_url", base_url)}
      {:error, reason} -> {:error, {:secrets_manager, reason}}
    end
  end

  defp decrypt_credential(%ProviderCredential{base_url: base_url, encrypted_payload: payload}) do
    case Vault.decrypt_map(payload) do
      {:ok, map} -> {:ok, Map.put(map, "base_url", base_url)}
      {:error, _} = err -> err
    end
  end
end
