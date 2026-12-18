defmodule YagyeCore.Portal.AllowlistGuard do
  @moduledoc false

  import Bitwise
  import Ecto.Query
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Repo

  def check_msisdn_rules(_merchant_code, nil), do: :ok
  def check_msisdn_rules(_merchant_code, ""), do: :ok

  def check_msisdn_rules(merchant_code, msisdn) do
    normalized = normalize_msisdn(msisdn)
    candidates = Enum.uniq([msisdn, normalized]) |> Enum.reject(&is_nil/1)

    blocked =
      Repo.exists?(
        from r in "portal_msisdn_blocklists",
          where:
            r.merchant_code == ^merchant_code and is_nil(r.deleted_at) and r.msisdn in ^candidates
      )

    cond do
      blocked -> {:error, :msisdn_blocked}
      msisdn_allowlist_active?(merchant_code) -> check_msisdn_allowlist(merchant_code, candidates)
      true -> :ok
    end
  end

  def check_email_rules(_merchant_code, nil), do: :ok
  def check_email_rules(_merchant_code, ""), do: :ok

  def check_email_rules(merchant_code, email) do
    email_down = String.downcase(email)

    blocked =
      Repo.exists?(
        from r in "portal_email_blocklists",
          where:
            r.merchant_code == ^merchant_code and is_nil(r.deleted_at) and
              fragment("lower(?)", r.email) == ^email_down
      )

    if blocked, do: {:error, :email_blocked}, else: :ok
  end

  def check_ip_rules(_merchant_code, nil), do: :ok
  def check_ip_rules(_merchant_code, ""), do: :ok

  def check_ip_rules(merchant_code, ip_str) do
    blocked_cidrs =
      Repo.all(
        from r in "portal_ip_blocklists",
          where: r.merchant_code == ^merchant_code and is_nil(r.deleted_at),
          select: r.cidr
      )

    if Enum.any?(blocked_cidrs, &ip_in_cidr?(ip_str, &1)) do
      {:error, :ip_blocked}
    else
      check_ip_allowlist(merchant_code, ip_str)
    end
  end

  def check_ip_by_merchant_id(_merchant_id, nil), do: :ok
  def check_ip_by_merchant_id(_merchant_id, ""), do: :ok

  def check_ip_by_merchant_id(merchant_id, ip_str) do
    case Repo.one(from m in Merchant, where: m.id == ^merchant_id, select: m.public_id) do
      nil -> :ok
      merchant_code -> check_ip_rules(merchant_code, ip_str)
    end
  end

  # ── Private helpers ──────────────────────────────────────────────────────────

  defp msisdn_allowlist_active?(merchant_code) do
    Repo.one(
      from r in "portal_msisdn_allowlists",
        where: r.merchant_code == ^merchant_code and is_nil(r.deleted_at),
        select: count()
    ) > 0
  end

  defp check_msisdn_allowlist(merchant_code, candidates) do
    allowed =
      Repo.exists?(
        from r in "portal_msisdn_allowlists",
          where:
            r.merchant_code == ^merchant_code and is_nil(r.deleted_at) and
              r.msisdn in ^candidates
      )

    if allowed, do: :ok, else: {:error, :msisdn_not_allowed}
  end

  defp check_ip_allowlist(merchant_code, ip_str) do
    allowed_cidrs =
      Repo.all(
        from r in "portal_ip_allowlists",
          where: r.merchant_code == ^merchant_code and is_nil(r.deleted_at),
          select: r.cidr
      )

    if allowed_cidrs != [] and not Enum.any?(allowed_cidrs, &ip_in_cidr?(ip_str, &1)) do
      {:error, :ip_not_allowed}
    else
      :ok
    end
  end

  defp ip_in_cidr?(ip_str, cidr_str) when is_binary(ip_str) and is_binary(cidr_str) do
    {addr_str, prefix_len} =
      case String.split(cidr_str, "/") do
        [addr] -> {addr, 32}
        [addr, len] -> {addr, String.to_integer(len)}
      end

    with {:ok, ip} <- :inet.parse_address(String.to_charlist(ip_str)),
         {:ok, net} <- :inet.parse_address(String.to_charlist(addr_str)) do
      mask = build_ipv4_mask(prefix_len)
      (ip_to_int(ip) &&& mask) == (ip_to_int(net) &&& mask)
    else
      _ -> false
    end
  rescue
    _ -> false
  end

  defp ip_in_cidr?(_, _), do: false

  defp ip_to_int({a, b, c, d}), do: a * 16_777_216 + b * 65_536 + c * 256 + d
  defp ip_to_int(_), do: 0

  defp build_ipv4_mask(len) when len in 1..32,
    do: bsl(0xFFFFFFFF, 32 - len) &&& 0xFFFFFFFF

  defp build_ipv4_mask(0), do: 0
  defp build_ipv4_mask(_), do: 0

  defp normalize_msisdn(nil), do: nil

  defp normalize_msisdn(msisdn) do
    msisdn = String.trim(msisdn)

    cond do
      String.starts_with?(msisdn, "+233") ->
        "0" <> String.slice(msisdn, 4, 20)

      String.starts_with?(msisdn, "233") and String.length(msisdn) >= 12 ->
        "0" <> String.slice(msisdn, 3, 20)

      true ->
        msisdn
    end
  end
end
