defmodule YagyeCore.Compliance do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Multi

  alias YagyeCore.Compliance.Commands.{
    DispositionScreeningHit,
    SubmitBeneficialOwner,
    SubmitKybDocument,
    SubmitOnboardingDetails
  }

  alias YagyeCore.Compliance.Schemas.{
    BeneficialOwner,
    KybDocument,
    ScreeningHit,
    ScreeningSubject,
    ServiceAgreement
  }

  alias YagyeCore.Compliance.Workers.{ScanDocumentWorker, ScreeningWorker}
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox
  alias YagyeCore.Repo
  alias YagyeCore.Shared.DocumentStore

  # ── Public API ───────────────────────────────────────────────────────────────

  # Merchant-facing path: stores business metadata AND transitions onboarding_state to basic_info_submitted.
  # For state-only transitions (ops tooling), use Merchants.submit_basic_info/2 instead.
  def submit_onboarding(merchant_id, attrs) do
    dispatch(%SubmitOnboardingDetails{
      merchant_id: merchant_id,
      business_type: Map.get(attrs, :business_type, attrs["business_type"]),
      website_url: Map.get(attrs, :website_url, attrs["website_url"]),
      expected_monthly_volume_minor:
        Map.get(
          attrs,
          :expected_monthly_volume_minor,
          attrs["expected_monthly_volume_minor"]
        ),
      expected_monthly_volume_currency:
        Map.get(
          attrs,
          :expected_monthly_volume_currency,
          attrs["expected_monthly_volume_currency"]
        )
    })
  end

  def add_beneficial_owner(merchant_id, attrs) do
    get = fn k -> Map.get(attrs, k, attrs[Atom.to_string(k)]) end

    dispatch(%SubmitBeneficialOwner{
      merchant_id: merchant_id,
      subject_ref: get.(:subject_ref),
      role: get.(:role),
      ownership_bps: get.(:ownership_bps),
      subject_name: get.(:subject_name),
      subject_dob: get.(:subject_dob)
    })
  end

  def upload_document(merchant_id, attrs) do
    dispatch(%SubmitKybDocument{
      merchant_id: merchant_id,
      kind: Map.get(attrs, :kind, attrs["kind"]),
      label: Map.get(attrs, :label, attrs["label"]),
      s3_key: Map.get(attrs, :s3_key, attrs["s3_key"]),
      checksum: Map.get(attrs, :checksum, attrs["checksum"]),
      uploaded_by: Map.get(attrs, :uploaded_by, attrs["uploaded_by"]),
      required_for_business_types:
        Map.get(attrs, :required_for_business_types, attrs["required_for_business_types"]) || []
    })
  end

  @doc """
  Step 1 of 3: Create a pending document record and return a presigned S3 PUT URL.
  The caller uploads the file to the URL, then calls `confirm_document_upload/2`.
  """
  def request_document_upload(merchant_code, attrs) do
    %{
      kind: kind,
      filename: filename,
      content_type: content_type,
      uploaded_by: uploaded_by,
      label: label,
      required_for: required_for
    } =
      parse_upload_attrs(attrs)

    with {:ok, merchant} <- resolve_merchant(merchant_code),
         document_id <- Uniq.UUID.uuid7(),
         {:ok, store} <-
           DocumentStore.presign_upload(merchant.id, kind, document_id, content_type) do
      purge_stale_pending_uploads(merchant.id, kind)

      insert_attrs = %{
        id: document_id,
        merchant_id: merchant.id,
        kind: kind,
        label: label || filename,
        filename: filename,
        status: "pending_upload",
        s3_key: store.s3_key,
        checksum: nil,
        uploaded_by: uploaded_by,
        required_for_business_types: required_for
      }

      case %KybDocument{} |> KybDocument.changeset(insert_attrs) |> Repo.insert() do
        {:ok, doc} -> {:ok, Map.merge(store, %{document_id: doc.id, document: doc})}
        {:error, changeset} -> {:error, changeset}
      end
    end
  end

  defp parse_upload_attrs(attrs) do
    get = fn key, default -> attrs[key] || attrs[Atom.to_string(key)] || default end

    %{
      kind: get.(:kind, nil),
      filename: get.(:filename, "document"),
      content_type: get.(:content_type, "application/octet-stream"),
      uploaded_by: get.(:uploaded_by, nil),
      label: get.(:label, nil),
      required_for: get.(:required_for_business_types, [])
    }
  end

  defp purge_stale_pending_uploads(merchant_id, kind) do
    # Discard orphaned pending_upload records for this kind (from browser-tab abandonment,
    # network failures, etc.) so they don't appear in list_documents ahead of real uploads.
    from(d in KybDocument,
      where: d.merchant_id == ^merchant_id and d.kind == ^kind and d.status == "pending_upload"
    )
    |> Repo.delete_all()
  end

  @doc "Step 3 of 3: Confirm a document upload by recording its checksum and marking it uploaded."
  def confirm_document_upload(document_id, checksum) do
    doc =
      try do
        Repo.get(KybDocument, document_id)
      rescue
        Ecto.Query.CastError -> nil
      end

    case doc do
      nil ->
        {:error, :not_found}

      doc ->
        result =
          doc
          |> KybDocument.upload_changeset(%{
            s3_key: doc.s3_key,
            checksum: checksum,
            status: "scan_pending",
            scan_status: "scan_pending"
          })
          |> Repo.update()

        case result do
          {:ok, updated_doc} ->
            %{document_id: updated_doc.id}
            |> ScanDocumentWorker.new()
            |> Oban.insert()

            {:ok, updated_doc}

          error ->
            error
        end
    end
  end

  def complete_document_scan(document_id, result) when result in [:clean, :infected] do
    doc =
      try do
        Repo.get(KybDocument, document_id)
      rescue
        Ecto.Query.CastError -> nil
      end

    case doc do
      nil ->
        {:error, :not_found}

      doc ->
        {status, scan_status} =
          case result do
            :clean -> {"uploaded", "clean"}
            :infected -> {"scan_failed", "infected"}
          end

        doc
        |> KybDocument.scan_complete_changeset(%{
          scan_status: scan_status,
          scanned_at: DateTime.utc_now(),
          status: status
        })
        |> Repo.update()
    end
  end

  @doc """
  Deletes a KYB document that belongs to `merchant_id`.
  Only allowed for documents in `pending_upload` or `uploaded` status —
  once review has started the record must remain for the audit trail.
  """
  def delete_document(merchant_id, document_id) do
    case Repo.get(KybDocument, document_id) do
      nil ->
        {:error, :not_found}

      %KybDocument{merchant_id: ^merchant_id, status: status}
      when status in ["pending_upload", "uploaded"] ->
        Repo.delete(%KybDocument{id: document_id})
        {:ok, :deleted}

      %KybDocument{merchant_id: ^merchant_id} ->
        {:error, :not_deletable}

      _other ->
        {:error, :not_found}
    end
  end

  @doc "Returns a presigned download URL for a KYB document (30-minute expiry)."
  def document_download_url(document_id) do
    case Repo.get(KybDocument, document_id) do
      nil -> {:error, :not_found}
      %{s3_key: nil} -> {:error, :not_uploaded}
      doc -> DocumentStore.presign_download(doc.s3_key)
    end
  end

  def disposition_hit(screening_hit_id, attrs) do
    dispatch(%DispositionScreeningHit{
      screening_hit_id: screening_hit_id,
      merchant_id: Map.get(attrs, :merchant_id, attrs["merchant_id"]),
      status: Map.get(attrs, :status, attrs["status"]),
      disposition_reason: Map.get(attrs, :disposition_reason, attrs["disposition_reason"]),
      dispositioned_by: Map.get(attrs, :dispositioned_by, attrs["dispositioned_by"])
    })
  end

  # Called after merchant creation to enrol the legal entity as a ScreeningSubject.
  # Returns {:ok, subject} on success; {:error, reason} on failure.
  def enrol_merchant_entity(merchant_id) do
    now = DateTime.utc_now()

    attrs = %{
      merchant_id: merchant_id,
      subject_type: "merchant",
      subject_id: merchant_id,
      screening_status: "pending",
      enrolled_at: now,
      next_screening_at: now,
      screening_frequency_days: 365
    }

    case %ScreeningSubject{} |> ScreeningSubject.changeset(attrs) |> Repo.insert() do
      {:ok, subject} ->
        Oban.insert(ScreeningWorker.new(%{subject_id: subject.id}))
        {:ok, subject}

      {:error, _} = err ->
        err
    end
  end

  def update_beneficial_owner(merchant_id, owner_id, attrs) do
    with {:ok, merchant} <- resolve_merchant(merchant_id),
         {:ok, owner} <- fetch_owner(merchant.id, owner_id) do
      Multi.new()
      |> Multi.update(:owner, BeneficialOwner.update_changeset(owner, attrs))
      |> Multi.insert(:outbox, fn %{owner: o} ->
        Outbox.build_changeset(o, "compliance.beneficial_owner_updated", %{
          beneficial_owner_id: o.id,
          merchant_id: o.merchant_id,
          role: o.role,
          ownership_bps: o.ownership_bps
        })
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{owner: o}} -> {:ok, o}
        {:error, _step, %Ecto.Changeset{} = cs, _} -> {:error, cs}
        {:error, _step, reason, _} -> {:error, reason}
      end
    end
  end

  def remove_beneficial_owner(merchant_id, owner_id) do
    with {:ok, merchant} <- resolve_merchant(merchant_id),
         {:ok, owner} <- fetch_owner(merchant.id, owner_id) do
      Multi.new()
      |> Multi.update(:owner, BeneficialOwner.remove_changeset(owner))
      |> Multi.insert(:outbox, fn %{owner: o} ->
        Outbox.build_changeset(o, "compliance.beneficial_owner_removed", %{
          beneficial_owner_id: o.id,
          merchant_id: o.merchant_id
        })
      end)
      |> Repo.transaction()
      |> case do
        {:ok, _} -> :ok
        {:error, _step, reason, _} -> {:error, reason}
      end
    end
  end

  def list_beneficial_owners(merchant_id) do
    with {:ok, merchant} <- resolve_merchant(merchant_id) do
      owners =
        from(b in BeneficialOwner,
          where: b.merchant_id == ^merchant.id and is_nil(b.removed_at),
          order_by: [asc: b.inserted_at]
        )
        |> Repo.all()

      {:ok, owners}
    end
  end

  def list_documents(merchant_id) do
    with {:ok, merchant} <- resolve_merchant(merchant_id) do
      docs =
        from(d in KybDocument,
          where: d.merchant_id == ^merchant.id,
          order_by: [asc: d.inserted_at]
        )
        |> Repo.all()

      {:ok, docs}
    end
  end

  # Returns the merchant's screening subjects and any open hits across them.
  def get_screening_status(merchant_id) do
    with {:ok, merchant} <- resolve_merchant(merchant_id) do
      subjects =
        from(s in ScreeningSubject,
          where: s.merchant_id == ^merchant.id,
          order_by: [asc: s.enrolled_at]
        )
        |> Repo.all()

      open_hits =
        from(h in ScreeningHit,
          where: h.merchant_id == ^merchant.id and h.status == "open",
          order_by: [desc: h.inserted_at]
        )
        |> Repo.all()

      {:ok, %{subjects: subjects, open_hits: open_hits}}
    end
  end

  # List all open screening hits, optionally filtered by list_type.
  def list_open_hits(opts \\ []) do
    list_type = Keyword.get(opts, :list_type)
    limit = Keyword.get(opts, :limit, 50)
    after_cursor = Keyword.get(opts, :after)

    query =
      from(h in ScreeningHit,
        where: h.status == "open",
        order_by: [desc: h.inserted_at]
      )

    query = if list_type, do: where(query, [h], h.list_type == ^list_type), else: query

    query =
      if after_cursor do
        where(query, [h], h.inserted_at < ^after_cursor)
      else
        query
      end

    hits = query |> limit(^(limit + 1)) |> Repo.all()
    has_more = length(hits) > limit
    records = Enum.take(hits, limit)
    next = if has_more, do: List.last(records) && List.last(records).inserted_at, else: nil
    {records, has_more, next}
  end

  # Internal — used by compliance tooling, not the merchant-facing API.
  def raise_screening_hit(attrs) do
    changeset = ScreeningHit.changeset(%ScreeningHit{}, attrs)

    Multi.new()
    |> Multi.insert(:hit, changeset)
    |> Multi.insert(:outbox, fn %{hit: hit} ->
      Outbox.build_changeset(hit, "compliance.screening_hit_raised", %{
        screening_hit_id: hit.id,
        merchant_id: hit.merchant_id,
        subject_type: hit.subject_type,
        list_type: hit.list_type,
        match_score: hit.match_score
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{hit: hit}} -> {:ok, hit}
      {:error, :hit, %Ecto.Changeset{} = cs, _} -> {:error, cs}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  # Returns true when all beneficial owners with ownership >= 25% have a
  # non-pending, non-blocked screening status. Called by Merchants.approve/2.
  def ubo_threshold_cleared?(merchant_id) do
    qualifying_ids =
      from(b in BeneficialOwner,
        where: b.merchant_id == ^merchant_id and b.ownership_bps >= 2500 and is_nil(b.removed_at),
        select: b.id
      )
      |> Repo.all()

    if qualifying_ids == [] do
      true
    else
      unscreened_count =
        from(s in ScreeningSubject,
          where:
            s.subject_type == "beneficial_owner" and
              s.subject_id in ^qualifying_ids and
              s.screening_status not in ["clean", "cleared", "confirmed_pep"],
          select: count(s.id)
        )
        |> Repo.one()

      unscreened_count == 0
    end
  end

  def list_service_agreements(merchant_id) do
    from(a in ServiceAgreement,
      where: a.merchant_id == ^merchant_id,
      order_by: [desc: a.inserted_at]
    )
    |> Repo.all()
  end

  def accept_service_agreement(merchant_id, attrs) do
    with {:ok, merchant} <- resolve_merchant(merchant_id) do
      attrs =
        attrs
        |> Map.put(:merchant_id, merchant.id)
        |> Map.put_new(:accepted_at, DateTime.utc_now())

      %ServiceAgreement{}
      |> ServiceAgreement.changeset(attrs)
      |> Repo.insert()
    end
  end

  def review_kyb_document(document_id, reviewer_code, attrs) do
    case Repo.get(KybDocument, document_id) do
      nil ->
        {:error, :not_found}

      doc ->
        doc
        |> KybDocument.review_changeset(
          attrs
          |> Map.put(:reviewed_by, reviewer_code)
          |> Map.put_new(:reviewed_at, DateTime.utc_now())
        )
        |> Repo.update()
    end
  end

  # ── Dispatch ─────────────────────────────────────────────────────────────────

  defp dispatch(%SubmitOnboardingDetails{} = cmd) do
    onboarding_meta = %{
      business_type: cmd.business_type,
      website_url: cmd.website_url,
      expected_monthly_volume_minor: cmd.expected_monthly_volume_minor,
      expected_monthly_volume_currency: cmd.expected_monthly_volume_currency
    }

    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      fetch_submittable(cmd.merchant_id)
    end)
    |> Multi.run(:updated, fn _repo, %{merchant: merchant} ->
      merged_meta = Map.merge(merchant.metadata || %{}, %{onboarding: onboarding_meta})

      merchant
      |> Ecto.Changeset.change(onboarding_state: "basic_info_submitted", metadata: merged_meta)
      |> Repo.update()
    end)
    |> Multi.insert(:outbox, fn %{updated: merchant} ->
      Outbox.build_changeset(merchant, "compliance.onboarding_submitted", %{
        merchant_id: merchant.id,
        business_type: cmd.business_type,
        website_url: cmd.website_url
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{updated: merchant}} -> {:ok, merchant}
      {:error, _step, %Ecto.Changeset{} = cs, _} -> {:error, cs}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  defp dispatch(%SubmitBeneficialOwner{} = cmd) do
    now = DateTime.utc_now()

    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      resolve_merchant(cmd.merchant_id)
    end)
    |> Multi.run(:owner, fn _repo, %{merchant: merchant} ->
      attrs = %{
        merchant_id: merchant.id,
        subject_ref: cmd.subject_ref,
        role: cmd.role,
        ownership_bps: cmd.ownership_bps,
        subject_name: cmd.subject_name,
        subject_dob: cmd.subject_dob
      }

      %BeneficialOwner{} |> BeneficialOwner.changeset(attrs) |> Repo.insert()
    end)
    |> Multi.run(:subject, fn _repo, %{merchant: merchant, owner: owner} ->
      attrs = %{
        merchant_id: merchant.id,
        subject_type: "beneficial_owner",
        subject_id: owner.id,
        screening_status: "pending",
        enrolled_at: now,
        next_screening_at: now,
        screening_frequency_days: 365
      }

      %ScreeningSubject{} |> ScreeningSubject.changeset(attrs) |> Repo.insert()
    end)
    |> Multi.insert(:outbox, fn %{owner: owner} ->
      Outbox.build_changeset(owner, "compliance.beneficial_owner_added", %{
        beneficial_owner_id: owner.id,
        merchant_id: owner.merchant_id,
        role: owner.role,
        ownership_bps: owner.ownership_bps
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{owner: owner, subject: subject}} ->
        Oban.insert(ScreeningWorker.new(%{subject_id: subject.id}))
        {:ok, owner}

      {:error, _step, %Ecto.Changeset{} = cs, _} ->
        {:error, cs}

      {:error, _step, reason, _} ->
        {:error, reason}
    end
  end

  defp dispatch(%SubmitKybDocument{} = cmd) do
    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      resolve_merchant(cmd.merchant_id)
    end)
    |> Multi.run(:doc, fn _repo, %{merchant: merchant} ->
      s3_key = cmd.s3_key || "kyb/pending/#{merchant.id}/#{cmd.kind}/#{Uniq.UUID.uuid7()}"

      attrs = %{
        merchant_id: merchant.id,
        kind: cmd.kind,
        label: cmd.label,
        s3_key: s3_key,
        checksum: cmd.checksum,
        uploaded_by: cmd.uploaded_by,
        required_for_business_types: cmd.required_for_business_types
      }

      %KybDocument{} |> KybDocument.changeset(attrs) |> Repo.insert()
    end)
    |> Multi.insert(:outbox, fn %{doc: doc} ->
      Outbox.build_changeset(doc, "compliance.kyb_document_uploaded", %{
        document_id: doc.id,
        merchant_id: doc.merchant_id,
        kind: doc.kind
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{doc: doc}} -> {:ok, doc}
      {:error, _step, %Ecto.Changeset{} = cs, _} -> {:error, cs}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  defp dispatch(%DispositionScreeningHit{} = cmd) do
    Multi.new()
    |> Multi.run(:hit, fn _repo, _changes ->
      fetch_open_hit(cmd.screening_hit_id, cmd.merchant_id)
    end)
    |> Multi.run(:updated, fn _repo, %{hit: hit} ->
      hit
      |> ScreeningHit.disposition_changeset(%{
        status: cmd.status,
        disposition_reason: cmd.disposition_reason,
        dispositioned_by: cmd.dispositioned_by,
        dispositioned_at: DateTime.utc_now()
      })
      |> Repo.update()
    end)
    |> Multi.insert(:outbox, fn %{updated: hit} ->
      Outbox.build_changeset(hit, "compliance.screening_hit_dispositioned", %{
        screening_hit_id: hit.id,
        merchant_id: hit.merchant_id,
        status: hit.status,
        disposition_reason: hit.disposition_reason
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{updated: hit}} -> {:ok, hit}
      {:error, _step, %Ecto.Changeset{} = cs, _} -> {:error, cs}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  # ── Private helpers ──────────────────────────────────────────────────────────

  defp fetch_submittable(public_id) do
    case Repo.get_by(Merchant, public_id: public_id) do
      %Merchant{onboarding_state: state} = m
      when state in ["registered", "basic_info_submitted"] ->
        {:ok, m}

      %Merchant{} ->
        {:error, :invalid_onboarding_state}

      nil ->
        {:error, :not_found}
    end
  end

  defp resolve_merchant(public_id) do
    case Repo.get_by(Merchant, public_id: public_id) do
      nil -> {:error, :not_found}
      merchant -> {:ok, merchant}
    end
  end

  defp fetch_owner(merchant_id, owner_id) do
    query =
      from o in BeneficialOwner,
        where: o.id == ^owner_id and o.merchant_id == ^merchant_id and is_nil(o.removed_at)

    case Repo.one(query) do
      nil -> {:error, :not_found}
      owner -> {:ok, owner}
    end
  end

  defp fetch_open_hit(hit_id, merchant_id) do
    case Repo.get_by(ScreeningHit, id: hit_id, merchant_id: merchant_id, status: "open") do
      nil -> {:error, :not_found}
      hit -> {:ok, hit}
    end
  end
end
