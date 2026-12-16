defmodule YagyeCore.Merchants do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Multi

  alias YagyeCore.Merchants.Workers.ApiKeyUsageWorker

  alias YagyeCore.Merchants.Commands.{
    ApproveMerchant,
    ApproveMerchantApplication,
    IssueApiKey,
    RegisterMerchant,
    RejectMerchantApplication,
    ResubmitMerchantApplication,
    RevokeApiKey,
    StartApplicationReview,
    StartKybReview,
    SubmitBasicInfo,
    SubmitKybDocuments,
    SubmitMerchantApplication
  }

  alias YagyeCore.Merchants.Events.{
    ApiKeyIssued,
    ApiKeyRevoked,
    ApplicationApproved,
    ApplicationRejected,
    ApplicationResubmitted,
    ApplicationReviewStarted,
    ApplicationSubmitted,
    KybBasicInfoSubmitted,
    KybDocumentsSubmitted,
    KybReviewStarted,
    MerchantApproved,
    MerchantRegistered
  }

  alias YagyeCore.Checkout.Schemas.MerchantCheckoutConfig
  alias YagyeCore.Compliance

  alias YagyeCore.Merchants.Schemas.{
    ApiKey,
    Merchant,
    MerchantAddress,
    MerchantApplication,
    MerchantContact,
    MerchantMode
  }

  alias YagyeCore.Outbox
  alias YagyeCore.Repo
  alias YagyeCore.Reserves
  alias YagyeCore.Settlement
  alias YagyeCore.Shared.Vault

  @max_active_keys_per_mode 20

  # ── Public API ───────────────────────────────────────────────────────────────

  def submit_application(attrs) do
    dispatch(%SubmitMerchantApplication{
      first_name: Map.get(attrs, :first_name, attrs["first_name"]),
      last_name: Map.get(attrs, :last_name, attrs["last_name"]),
      email: Map.get(attrs, :email, attrs["email"]),
      phone_number: Map.get(attrs, :phone_number, attrs["phone_number"]),
      job_title: Map.get(attrs, :job_title, attrs["job_title"]),
      legal_name: Map.get(attrs, :legal_name, attrs["legal_name"]),
      trading_name: Map.get(attrs, :trading_name, attrs["trading_name"]),
      country: Map.get(attrs, :country, attrs["country"]),
      default_currency: Map.get(attrs, :default_currency, attrs["default_currency"]),
      industry: Map.get(attrs, :industry, attrs["industry"]),
      employee_range: Map.get(attrs, :employee_range, attrs["employee_range"]),
      annual_tpv_estimate: Map.get(attrs, :annual_tpv_estimate, attrs["annual_tpv_estimate"]),
      website_url: Map.get(attrs, :website_url, attrs["website_url"]),
      use_case: Map.get(attrs, :use_case, attrs["use_case"]),
      expected_methods: Map.get(attrs, :expected_methods, attrs["expected_methods"]) || []
    })
  end

  def start_application_review(application_id, reviewed_by, review_notes \\ nil) do
    dispatch(%StartApplicationReview{
      application_id: application_id,
      reviewed_by: reviewed_by,
      review_notes: review_notes
    })
  end

  def approve_application(application_id, approved_by) do
    dispatch(%ApproveMerchantApplication{
      application_id: application_id,
      approved_by: approved_by
    })
  end

  def reject_application(application_id, rejected_by, reason) do
    dispatch(%RejectMerchantApplication{
      application_id: application_id,
      rejected_by: rejected_by,
      reason: reason
    })
  end

  def resubmit_application(merchant_code, resubmitted_by) do
    dispatch(%ResubmitMerchantApplication{
      merchant_id: merchant_code,
      resubmitted_by: resubmitted_by
    })
  end

  def get_latest_application(merchant_id) do
    Repo.one(
      from(a in MerchantApplication,
        where: a.merchant_id == ^merchant_id,
        order_by: [desc: a.inserted_at],
        limit: 1
      )
    )
  end

  def create_merchant(attrs) do
    dispatch(%RegisterMerchant{
      legal_name: Map.get(attrs, :legal_name, attrs["legal_name"]),
      trading_name: Map.get(attrs, :trading_name, attrs["trading_name"]),
      country: Map.get(attrs, :country, attrs["country"]),
      default_currency: Map.get(attrs, :default_currency, attrs["default_currency"]),
      metadata: Map.get(attrs, :metadata, attrs["metadata"])
    })
  end

  def suspend_merchant(merchant_id, suspended_by) do
    with {:ok, merchant} <- get_merchant_by_id(merchant_id) do
      do_suspend(merchant, suspended_by)
    end
  end

  def unsuspend_merchant(merchant_id, reinstated_by) do
    with {:ok, merchant} <- get_merchant_by_id(merchant_id) do
      do_unsuspend(merchant, reinstated_by)
    end
  end

  def enable_sandbox_mode(merchant_id, granted_by) do
    with {:ok, merchant} <- get_merchant_by_id(merchant_id) do
      Multi.new()
      |> Multi.run(:mode, fn _repo, _changes ->
        grant_mode(merchant_id, :sandbox)
      end)
      |> Multi.insert(
        :outbox,
        Outbox.build_changeset(merchant, "merchant.sandbox_enabled", %{
          merchant_code: merchant.public_id,
          granted_by: granted_by
        })
      )
      |> Repo.transaction()
      |> case do
        {:ok, _} ->
          # Auto-issue a default publishable sandbox key, mirroring the simulation key
          # issued at merchant registration. Non-fatal — sandbox mode is already enabled.
          issue_api_key(merchant.public_id, %{
            mode: "sandbox",
            kind: "publishable",
            label: "Default sandbox publishable key",
            scopes: [],
            created_by: granted_by || "system"
          })

          {:ok, :enabled}

        {:error, _step, reason, _} ->
          {:error, reason}
      end
    end
  end

  # State-only transition for ops tooling. Business metadata is stored via Compliance.submit_onboarding/2.
  def submit_basic_info(merchant_id, submitted_by) do
    dispatch(%SubmitBasicInfo{merchant_id: merchant_id, submitted_by: submitted_by})
  end

  def submit_documents(merchant_id, submitted_by) do
    dispatch(%SubmitKybDocuments{merchant_id: merchant_id, submitted_by: submitted_by})
  end

  def start_review(merchant_id, reviewed_by) do
    dispatch(%StartKybReview{merchant_id: merchant_id, reviewed_by: reviewed_by})
  end

  def approve(merchant_id, approved_by) do
    dispatch(%ApproveMerchant{merchant_id: merchant_id, approved_by: approved_by})
  end

  def check_live_capable?(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      %Merchant{kyb_tier: tier} when tier >= 3 -> :ok
      %Merchant{} -> {:error, :kyb_required}
      nil -> {:error, :not_found}
    end
  end

  def issue_api_key(merchant_id, attrs) do
    dispatch(%IssueApiKey{
      merchant_id: merchant_id,
      mode: Map.get(attrs, :mode, attrs["mode"]),
      kind: Map.get(attrs, :kind, attrs["kind"]),
      label: Map.get(attrs, :label, attrs["label"]) || "",
      scopes: Map.get(attrs, :scopes, attrs["scopes"]) || [],
      expires_at: Map.get(attrs, :expires_at, attrs["expires_at"]),
      created_by: Map.get(attrs, :created_by, attrs["created_by"])
    })
  end

  def revoke_api_key(api_key_id, merchant_id, revoked_by) do
    dispatch(%RevokeApiKey{
      api_key_id: api_key_id,
      merchant_id: merchant_id,
      revoked_by: revoked_by
    })
  end

  # Returns {:ok, api_key} where api_key has :merchant preloaded, or {:error, :invalid_credentials}.
  # On miss, hashes the key anyway to normalise timing and prevent prefix-enumeration.
  def authenticate(raw_key) do
    key_prefix = String.slice(raw_key, 0, 24)
    computed_hash = sha256_hex(raw_key)

    case get_active_key_by_prefix(key_prefix) do
      {:ok, %ApiKey{kind: "publishable"} = api_key} ->
        if Plug.Crypto.secure_compare(raw_key, api_key.key_prefix) do
          {:ok, api_key}
        else
          {:error, :invalid_credentials}
        end

      {:ok, %ApiKey{kind: "secret"} = api_key} ->
        if Plug.Crypto.secure_compare(computed_hash, api_key.secret_hash) do
          {:ok, api_key}
        else
          {:error, :invalid_credentials}
        end

      {:error, :not_found} ->
        # Consume the already-computed hash so timing mirrors the found-key path.
        _ = computed_hash
        {:error, :invalid_credentials}
    end
  end

  def get_merchant(public_id) do
    case Repo.get_by(Merchant, public_id: public_id) do
      nil -> {:error, :not_found}
      merchant -> {:ok, merchant}
    end
  end

  def get_merchant_by_id(id) do
    case Repo.get(Merchant, id) do
      nil -> {:error, :not_found}
      merchant -> {:ok, merchant}
    end
  end

  def list_merchants(opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    offset = Keyword.get(opts, :offset, 0)

    merchants =
      from(m in Merchant,
        order_by: [desc: m.inserted_at],
        limit: ^limit,
        offset: ^offset
      )
      |> Repo.all()

    {:ok, merchants}
  end

  def schedule_key_usage(api_key_id) do
    ApiKeyUsageWorker.new(%{"api_key_id" => api_key_id}) |> Oban.insert()
    :ok
  end

  def get_api_key(public_id, merchant_id) do
    case Repo.get_by(ApiKey, public_id: public_id, merchant_id: merchant_id) do
      nil -> {:error, :not_found}
      key -> {:ok, key}
    end
  end

  def list_api_keys(merchant_id) do
    keys =
      from(k in ApiKey,
        where: k.merchant_id == ^merchant_id and is_nil(k.revoked_at),
        order_by: [desc: k.inserted_at]
      )
      |> Repo.all()

    {:ok, keys}
  end

  def get_contact(merchant_id) do
    Repo.get_by(MerchantContact, merchant_id: merchant_id)
  end

  def list_addresses(merchant_id) do
    from(a in MerchantAddress, where: a.merchant_id == ^merchant_id)
    |> Repo.all()
  end

  def update_merchant_profile(public_id, attrs) do
    with {:ok, merchant} <- get_merchant(public_id) do
      merchant
      |> Merchant.changeset(
        Map.take(attrs, ~w[business_type registration_type category tin registration_number]a)
      )
      |> Repo.update()
    end
  end

  def get_receipt_settings(merchant_code) do
    case get_merchant(merchant_code) do
      {:ok, merchant} -> {:ok, merchant.receipt_settings}
      error -> error
    end
  end

  @valid_receipt_keys ~w[show_fee show_address show_phone show_powered_by custom_note]

  def update_receipt_settings(merchant_code, settings) when is_map(settings) do
    with {:ok, merchant} <- get_merchant(merchant_code) do
      filtered = Map.take(settings, @valid_receipt_keys)

      merchant
      |> Merchant.changeset(%{receipt_settings: filtered})
      |> Repo.update()
    end
  end

  def upsert_contact(merchant_id, attrs) do
    existing = Repo.get_by(MerchantContact, merchant_id: merchant_id)
    contact = existing || %MerchantContact{merchant_id: merchant_id}

    contact
    |> MerchantContact.changeset(Map.put(attrs, :merchant_id, merchant_id))
    |> Repo.insert_or_update()
  end

  def upsert_address(merchant_id, address_type, attrs) do
    existing = Repo.get_by(MerchantAddress, merchant_id: merchant_id, address_type: address_type)
    address = existing || %MerchantAddress{}

    address
    |> MerchantAddress.changeset(
      attrs
      |> Map.put(:merchant_id, merchant_id)
      |> Map.put(:address_type, address_type)
    )
    |> Repo.insert_or_update()
  end

  def live_mode_enabled?(merchant_id) do
    Repo.exists?(
      from(m in MerchantMode,
        where: m.merchant_id == ^merchant_id and m.mode == :live
      )
    )
  end

  def sandbox_mode_enabled?(merchant_id) do
    Repo.exists?(
      from(m in MerchantMode,
        where: m.merchant_id == ^merchant_id and m.mode == :sandbox
      )
    )
  end

  # ── Dispatch ─────────────────────────────────────────────────────────────────

  defp dispatch(%SubmitMerchantApplication{} = cmd) do
    attrs = %{
      public_id: "app_#{Uniq.UUID.uuid7()}",
      status: "submitted",
      first_name: cmd.first_name,
      last_name: cmd.last_name,
      email: cmd.email && String.downcase(String.trim(cmd.email)),
      phone_number: cmd.phone_number,
      job_title: cmd.job_title,
      legal_name: cmd.legal_name,
      trading_name: cmd.trading_name,
      country: cmd.country && String.upcase(cmd.country),
      default_currency: cmd.default_currency && String.upcase(cmd.default_currency),
      industry: cmd.industry,
      employee_range: cmd.employee_range,
      annual_tpv_estimate: cmd.annual_tpv_estimate,
      website_url: cmd.website_url,
      use_case: cmd.use_case,
      expected_methods: cmd.expected_methods
    }

    %MerchantApplication{}
    |> MerchantApplication.changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, application} ->
        event = %ApplicationSubmitted{
          application_id: application.id,
          public_id: application.public_id,
          email: application.email,
          legal_name: application.legal_name,
          trading_name: application.trading_name,
          country: application.country,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {application, event}}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  defp dispatch(%StartApplicationReview{} = cmd) do
    case fetch_application_in_state(cmd.application_id, "submitted") do
      {:ok, application} ->
        application
        |> MerchantApplication.review_changeset(%{
          status: "under_review",
          reviewed_by: cmd.reviewed_by,
          review_notes: cmd.review_notes,
          reviewed_at: DateTime.utc_now()
        })
        |> Repo.update()
        |> case do
          {:ok, updated} ->
            event = %ApplicationReviewStarted{
              application_id: updated.id,
              reviewed_by: cmd.reviewed_by,
              occurred_at: DateTime.utc_now()
            }

            {:ok, {updated, event}}

          {:error, changeset} ->
            {:error, changeset}
        end

      error ->
        error
    end
  end

  defp dispatch(%ApproveMerchantApplication{} = cmd) do
    Multi.new()
    |> Multi.run(:application, fn _repo, _changes ->
      fetch_application_in_state(cmd.application_id, "under_review")
    end)
    |> Multi.run(:sod_check, fn _repo, %{application: application} ->
      if application.reviewed_by == cmd.approved_by do
        {:error, :sod_violation}
      else
        {:ok, :cleared}
      end
    end)
    |> Multi.insert(:merchant, fn %{application: application} ->
      %Merchant{}
      |> Merchant.changeset(%{
        public_id: "mch_#{Uniq.UUID.uuid7()}",
        legal_name: application.legal_name,
        trading_name: application.trading_name,
        country: application.country,
        default_currency: application.default_currency,
        industry: application.industry,
        employee_range: application.employee_range,
        annual_tpv_estimate: application.annual_tpv_estimate,
        website_url: application.website_url,
        api_version: "2026-01-01",
        metadata: %{}
      })
      |> Ecto.Changeset.change(%{
        onboarding_state: "under_review",
        reviewed_by: application.reviewed_by
      })
    end)
    |> Multi.run(:mode, fn _repo, %{merchant: merchant} ->
      grant_mode(merchant.id, :simulation)
    end)
    |> Multi.update(:approved_application, fn %{application: application, merchant: merchant} ->
      MerchantApplication.approve_changeset(application, %{
        status: "approved",
        approved_by: cmd.approved_by,
        merchant_id: merchant.id
      })
    end)
    |> Multi.insert(:outbox, fn %{merchant: merchant} ->
      Outbox.build_changeset(merchant, "merchant.registered", %{
        merchant_code: merchant.public_id,
        legal_name: merchant.legal_name,
        trading_name: merchant.trading_name,
        country: merchant.country,
        default_currency: merchant.default_currency
      })
    end)
    |> Multi.insert(:outbox_approved, fn %{approved_application: application, merchant: merchant} ->
      Outbox.build_changeset(application, "merchant.application.approved", %{
        public_id: application.public_id,
        merchant_id: merchant.id,
        merchant_code: merchant.public_id,
        approved_by: cmd.approved_by
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{approved_application: application, merchant: merchant}} ->
        Compliance.enrol_merchant_entity(merchant.id)

        event = %ApplicationApproved{
          application_id: application.id,
          approved_by: cmd.approved_by,
          merchant_id: merchant.id,
          merchant_public_id: merchant.public_id,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {application, merchant, event}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp dispatch(%RejectMerchantApplication{} = cmd) do
    with {:ok, application} <- fetch_rejectable_application(cmd.application_id) do
      Multi.new()
      |> Multi.update(:application, fn _changes ->
        MerchantApplication.reject_changeset(application, %{
          status: "rejected",
          rejected_reason: cmd.reason
        })
      end)
      |> Multi.run(:merchant_state, fn _repo, _changes ->
        reset_merchant_onboarding_state(application.merchant_id)
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{application: updated}} ->
          event = %ApplicationRejected{
            application_id: updated.id,
            rejected_by: cmd.rejected_by,
            reason: cmd.reason,
            occurred_at: DateTime.utc_now()
          }

          {:ok, {updated, event}}

        {:error, _step, reason, _} ->
          {:error, reason}
      end
    end
  end

  defp dispatch(%RegisterMerchant{} = cmd) do
    attrs = %{
      public_id: "mch_#{Uniq.UUID.uuid7()}",
      legal_name: cmd.legal_name,
      trading_name: cmd.trading_name,
      country: cmd.country && String.upcase(cmd.country),
      default_currency: cmd.default_currency && String.upcase(cmd.default_currency),
      api_version: "2026-01-01",
      metadata: cmd.metadata || %{}
    }

    Multi.new()
    |> Multi.insert(:merchant, Merchant.changeset(%Merchant{}, attrs))
    |> Multi.run(:mode, fn _repo, %{merchant: merchant} ->
      grant_mode(merchant.id, :simulation)
    end)
    |> Multi.insert(:outbox, fn %{merchant: merchant} ->
      Outbox.build_changeset(merchant, "merchant.registered", %{
        merchant_code: merchant.public_id,
        legal_name: merchant.legal_name,
        trading_name: merchant.trading_name,
        country: merchant.country,
        default_currency: merchant.default_currency
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{merchant: merchant}} ->
        Compliance.enrol_merchant_entity(merchant.id)

        event = %MerchantRegistered{
          merchant_id: merchant.id,
          public_id: merchant.public_id,
          legal_name: merchant.legal_name,
          trading_name: merchant.trading_name,
          country: merchant.country,
          default_currency: merchant.default_currency,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {merchant, event}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp dispatch(%SubmitBasicInfo{} = cmd) do
    transition(:basic_info_submitted, cmd.merchant_id, fn merchant ->
      Merchant.onboarding_changeset(merchant, %{
        onboarding_state: "basic_info_submitted",
        kyb_tier: 1
      })
    end)
    |> case do
      {:ok, merchant} ->
        event = %KybBasicInfoSubmitted{
          merchant_id: merchant.id,
          submitted_by: cmd.submitted_by,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {merchant, event}}

      error ->
        error
    end
  end

  defp dispatch(%SubmitKybDocuments{} = cmd) do
    transition(:documents_submitted, cmd.merchant_id, fn merchant ->
      Merchant.onboarding_changeset(merchant, %{
        onboarding_state: "documents_submitted",
        kyb_tier: 2
      })
    end)
    |> case do
      {:ok, merchant} ->
        event = %KybDocumentsSubmitted{
          merchant_id: merchant.id,
          submitted_by: cmd.submitted_by,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {merchant, event}}

      error ->
        error
    end
  end

  defp dispatch(%StartKybReview{} = cmd) do
    transition(:under_review, cmd.merchant_id, fn merchant ->
      Merchant.onboarding_changeset(merchant, %{
        onboarding_state: "under_review",
        reviewed_by: cmd.reviewed_by
      })
    end)
    |> case do
      {:ok, merchant} ->
        event = %KybReviewStarted{
          merchant_id: merchant.id,
          reviewed_by: cmd.reviewed_by,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {merchant, event}}

      error ->
        error
    end
  end

  defp dispatch(%ApproveMerchant{} = cmd) do
    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      fetch_approvable(cmd.merchant_id)
    end)
    |> Multi.run(:sod_check, fn _repo, %{merchant: merchant} ->
      if merchant.reviewed_by && merchant.reviewed_by == cmd.approved_by do
        {:error, :sod_violation}
      else
        {:ok, :cleared}
      end
    end)
    |> Multi.run(:threshold_check, fn _repo, %{merchant: merchant} ->
      if Compliance.ubo_threshold_cleared?(merchant.id) do
        {:ok, :cleared}
      else
        {:error, :unscreened_ubos}
      end
    end)
    |> Multi.update(:approved, fn %{merchant: merchant} ->
      Merchant.onboarding_changeset(merchant, %{
        status: "approved",
        onboarding_state: "approved",
        kyb_tier: 3,
        approved_by: cmd.approved_by
      })
    end)
    |> Multi.run(:mode, fn _repo, %{approved: merchant} ->
      grant_mode(merchant.id, :live)
    end)
    |> Multi.run(:provision_reserves, fn _repo, %{approved: merchant} ->
      provision_live_defaults(merchant.id)
    end)
    |> Multi.run(:unlock_methods, fn _repo, %{approved: merchant} ->
      from(c in MerchantCheckoutConfig, where: c.merchant_id == ^merchant.id)
      |> Repo.update_all(
        set: [
          allowed_methods: ["mobile_money", "card", "bank_transfer"],
          updated_at: DateTime.utc_now(:microsecond)
        ]
      )

      {:ok, :done}
    end)
    |> Multi.insert(:outbox, fn %{approved: merchant} ->
      Outbox.build_changeset(merchant, "merchant.approved", %{
        merchant_code: merchant.public_id,
        approved_by: cmd.approved_by
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{approved: merchant}} ->
        event = %MerchantApproved{
          merchant_id: merchant.id,
          approved_by: cmd.approved_by,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {merchant, event}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp dispatch(%IssueApiKey{} = cmd) do
    {raw_key, key_prefix, secret_hash} = generate_key_material(cmd.kind, cmd.mode)
    secret_encrypted = if secret_hash, do: Vault.encrypt_api_key(raw_key), else: nil

    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      resolve_merchant(cmd.merchant_id)
    end)
    |> Multi.run(:key_count_check, fn repo, %{merchant: merchant} ->
      count =
        from(k in ApiKey,
          where: k.merchant_id == ^merchant.id,
          where: k.mode == ^cmd.mode,
          where: is_nil(k.revoked_at),
          select: count(k.id)
        )
        |> repo.one()

      if count >= @max_active_keys_per_mode do
        {:error, :key_limit_reached}
      else
        {:ok, count}
      end
    end)
    |> Multi.insert(:api_key, fn %{merchant: merchant} ->
      attrs = %{
        public_id: "key_#{Uniq.UUID.uuid7()}",
        merchant_id: merchant.id,
        mode: cmd.mode,
        kind: to_string(cmd.kind),
        label: cmd.label || "",
        key_prefix: key_prefix,
        secret_hash: secret_hash,
        secret_encrypted: secret_encrypted,
        scopes: cmd.scopes,
        expires_at: cmd.expires_at,
        created_by: cmd.created_by
      }

      ApiKey.changeset(%ApiKey{}, attrs)
    end)
    |> Multi.insert(:outbox, fn %{api_key: api_key, merchant: merchant} ->
      Outbox.build_changeset(
        api_key,
        "api_key.issued",
        %{
          key_id: api_key.public_id,
          merchant_code: merchant.public_id,
          mode: api_key.mode,
          kind: api_key.kind,
          label: api_key.label,
          key_prefix: api_key.key_prefix,
          scopes: api_key.scopes,
          active: true,
          expires_at: api_key.expires_at && DateTime.to_iso8601(api_key.expires_at),
          created_by: api_key.created_by
        },
        destination: "kafka:yagye.api_keys.v1"
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{api_key: api_key}} ->
        event = %ApiKeyIssued{
          api_key_id: api_key.id,
          public_id: api_key.public_id,
          merchant_id: api_key.merchant_id,
          mode: api_key.mode,
          kind: api_key.kind,
          label: api_key.label,
          key_prefix: api_key.key_prefix,
          scopes: api_key.scopes,
          expires_at: api_key.expires_at,
          created_by: api_key.created_by,
          occurred_at: DateTime.utc_now()
        }

        # raw_key is returned here and ONLY here — never stored, never logged
        {:ok, {api_key, raw_key, event}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp dispatch(%RevokeApiKey{} = cmd) do
    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      resolve_merchant(cmd.merchant_id)
    end)
    |> Multi.run(:api_key, fn _repo, %{merchant: merchant} ->
      query =
        from(k in ApiKey,
          where: k.public_id == ^cmd.api_key_id,
          where: k.merchant_id == ^merchant.id,
          where: is_nil(k.revoked_at)
        )

      one_or_error(query)
    end)
    |> Multi.update(:revoked, fn %{api_key: api_key} ->
      Ecto.Changeset.change(api_key, revoked_at: DateTime.utc_now())
    end)
    |> Multi.insert(:outbox, fn %{revoked: api_key, merchant: merchant} ->
      Outbox.build_changeset(
        api_key,
        "api_key.revoked",
        %{
          key_id: api_key.public_id,
          merchant_code: merchant.public_id,
          active: false,
          revoked_at: DateTime.to_iso8601(api_key.revoked_at),
          revoked_by: cmd.revoked_by
        },
        destination: "kafka:yagye.api_keys.v1"
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{revoked: api_key}} ->
        event = %ApiKeyRevoked{
          api_key_id: api_key.id,
          merchant_id: api_key.merchant_id,
          revoked_by: cmd.revoked_by,
          occurred_at: DateTime.utc_now()
        }

        {:ok, {api_key, event}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp dispatch(%ResubmitMerchantApplication{} = cmd) do
    with {:ok, merchant} <- resolve_merchant(cmd.merchant_id),
         {:ok, application} <- fetch_rejected_application(merchant.id) do
      Multi.new()
      |> Multi.update(:application, MerchantApplication.resubmit_changeset(application))
      |> Multi.update(:merchant, fn _changes ->
        Merchant.onboarding_changeset(merchant, %{onboarding_state: "documents_submitted"})
      end)
      |> Multi.insert(:outbox, fn %{application: updated} ->
        Outbox.build_changeset(updated, "merchant.application.resubmitted", %{
          application_id: updated.id,
          merchant_id: merchant.id,
          merchant_code: merchant.public_id,
          resubmitted_by: cmd.resubmitted_by
        })
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{application: updated}} ->
          event = %ApplicationResubmitted{
            application_id: updated.id,
            merchant_id: merchant.id,
            resubmitted_by: cmd.resubmitted_by,
            occurred_at: DateTime.utc_now()
          }

          {:ok, {updated, event}}

        {:error, _step, reason, _} ->
          {:error, reason}
      end
    end
  end

  # ── Private helpers ──────────────────────────────────────────────────────────

  defp do_suspend(%Merchant{activity_state: "suspended"} = merchant, _suspended_by) do
    {:ok, merchant}
  end

  defp do_suspend(merchant, suspended_by) do
    Multi.new()
    |> Multi.update(:merchant, Merchant.suspend_changeset(merchant))
    |> Multi.insert(:outbox, fn %{merchant: m} ->
      Outbox.build_changeset(m, "merchant.suspended", %{
        merchant_code: m.public_id,
        suspended_by: suspended_by
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{merchant: m}} -> {:ok, m}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  defp do_unsuspend(%Merchant{activity_state: state} = merchant, _reinstated_by)
       when state != "suspended" do
    {:ok, merchant}
  end

  defp do_unsuspend(merchant, reinstated_by) do
    Multi.new()
    |> Multi.update(:merchant, Merchant.unsuspend_changeset(merchant))
    |> Multi.insert(:outbox, fn %{merchant: m} ->
      Outbox.build_changeset(m, "merchant.reinstated", %{
        merchant_code: m.public_id,
        reinstated_by: reinstated_by
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{merchant: m}} -> {:ok, m}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  def grant_sandbox_mode(merchant_id) do
    grant_mode(merchant_id, :sandbox)
  end

  defp grant_mode(merchant_id, mode) do
    %MerchantMode{}
    |> MerchantMode.changeset(%{
      merchant_id: merchant_id,
      mode: mode,
      enabled_at: DateTime.utc_now()
    })
    |> Repo.insert(on_conflict: :nothing, conflict_target: [:merchant_id, :mode])
  end

  defp fetch_approvable(id_or_public_id) do
    case find_merchant(id_or_public_id) do
      %Merchant{status: "registered", onboarding_state: "under_review"} = m -> {:ok, m}
      %Merchant{status: "approved"} -> {:error, :invalid_state}
      %Merchant{} -> {:error, :not_kyb_ready}
      nil -> {:error, :not_found}
    end
  end

  @onboarding_predecessors %{
    "basic_info_submitted" => "registered",
    "documents_submitted" => "basic_info_submitted",
    "under_review" => "documents_submitted"
  }

  defp transition(name, id_or_public_id, changeset_fn) do
    expected_predecessor = @onboarding_predecessors[to_string(name)]

    case find_merchant(id_or_public_id) do
      %Merchant{onboarding_state: ^expected_predecessor} = merchant ->
        merchant |> changeset_fn.() |> Repo.update()

      %Merchant{} ->
        {:error, :invalid_state}

      nil ->
        {:error, :not_found}
    end
  end

  defp resolve_merchant(id_or_public_id) do
    case find_merchant(id_or_public_id) do
      nil -> {:error, :not_found}
      merchant -> {:ok, merchant}
    end
  end

  defp find_merchant("mch_" <> _ = public_id), do: Repo.get_by(Merchant, public_id: public_id)

  defp find_merchant(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Merchant, uuid)
      :error -> Repo.get_by(Merchant, public_id: id)
    end
  end

  defp find_merchant(_), do: nil

  defp get_active_key_by_prefix(key_prefix) do
    now = DateTime.utc_now()

    query =
      from(k in ApiKey,
        where: k.key_prefix == ^key_prefix,
        where: is_nil(k.revoked_at),
        where: is_nil(k.expires_at) or k.expires_at > ^now,
        preload: [:merchant]
      )

    one_or_error(query)
  end

  # Key format: ysk_{mode}_{random} (52 chars) for secret, ypk_{mode}_{random} (24 chars) for publishable.
  # Secret keys: first 24 chars stored as prefix for O(1) DB lookup; full key is SHA-256 hashed.
  # SHA-256 is correct here — the key already has 256 bits of entropy so slow hashing adds no security,
  # only latency. Publishable keys: 24 chars total — the whole key IS the prefix (no hash needed).
  defp generate_key_material(kind, mode) when is_atom(kind),
    do: generate_key_material(to_string(kind), mode)

  defp generate_key_material("secret", mode) do
    mode_tag = if mode == :live, do: "live", else: "test"
    random = :crypto.strong_rand_bytes(32) |> Base.encode64(padding: false)
    raw = "ysk_#{mode_tag}_#{random}"
    prefix = String.slice(raw, 0, 24)
    hash = sha256_hex(raw)
    {raw, prefix, hash}
  end

  defp generate_key_material("publishable", mode) do
    mode_tag = if mode == :live, do: "live", else: "test"

    # "ypk_test_" or "ypk_live_" = 9 chars; 15 random chars → total 24 chars = whole key = prefix.
    random = :crypto.strong_rand_bytes(12) |> Base.encode64(padding: false) |> String.slice(0, 15)
    raw = "ypk_#{mode_tag}_#{random}"
    {raw, raw, nil}
  end

  defp sha256_hex(value),
    do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

  defp one_or_error(query) do
    case Repo.one(query) do
      nil -> {:error, :not_found}
      record -> {:ok, record}
    end
  end

  defp fetch_application_in_state(public_id, expected_status) do
    case Repo.get_by(MerchantApplication, public_id: public_id) do
      %MerchantApplication{status: ^expected_status} = app -> {:ok, app}
      %MerchantApplication{} -> {:error, :invalid_state}
      nil -> {:error, :not_found}
    end
  end

  defp fetch_rejectable_application(public_id) do
    case Repo.get_by(MerchantApplication, public_id: public_id) do
      %MerchantApplication{status: s} = app when s in ["submitted", "under_review"] -> {:ok, app}
      %MerchantApplication{} -> {:error, :invalid_state}
      nil -> {:error, :not_found}
    end
  end

  defp fetch_rejected_application(merchant_id) do
    query =
      from(a in MerchantApplication,
        where: a.merchant_id == ^merchant_id and a.status == "rejected",
        order_by: [desc: a.inserted_at],
        limit: 1
      )

    case Repo.one(query) do
      nil -> {:error, :no_rejected_application}
      application -> {:ok, application}
    end
  end

  defp reset_merchant_onboarding_state(nil), do: {:ok, nil}

  defp reset_merchant_onboarding_state(merchant_id) do
    Repo.get!(Merchant, merchant_id)
    |> Merchant.onboarding_changeset(%{onboarding_state: "documents_submitted"})
    |> Repo.update()
  end

  # Provisions default reserve policy (Track A) and settlement controls (Track B)
  # for a newly live merchant. The 10% rolling reserve / 60-day hold is calibrated
  # to Ghana's 30-day MoMo dispute window plus a 30-day buffer. Both tracks default
  # to zero without this step, so a live merchant would have no reserve protection.
  defp provision_live_defaults(merchant_id) do
    reserve_attrs = %{
      mode: "live",
      kind: "rolling",
      currency: "GHS",
      percentage_bps: 1_000,
      hold_days: 60,
      reason: "Default rolling reserve auto-provisioned at KYB approval"
    }

    controls_attrs = %{
      merchant_id: merchant_id,
      reserve_rate_bps: 1_000,
      reserve_release_days: 60,
      updated_by: "system"
    }

    with {:ok, _} <- Reserves.system_create_policy(merchant_id, reserve_attrs),
         {:ok, _} <- Settlement.upsert_settlement_controls(merchant_id, controls_attrs) do
      {:ok, :provisioned}
    end
  end
end
