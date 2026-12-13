defmodule Netim.Domain do
  @moduledoc """
  Domain functions and operations for checking, buying, and transferring.
  """
  use TypedEctoSchema

  require Logger

  alias Netim.Domain.Check, as: DomainCheck
  alias Netim.Domain.List, as: DomainList
  alias Netim.Domain.Price, as: DomainPrice
  alias Netim.Fault
  alias Netim.Operation
  alias Netim.Session
  alias Netim.Soap, as: NetimSoap

  @domain_statuses [
    pending: "PENDING",
    error: "ERROR",
    parked: "ACTIVE, NOT DELEGATED",
    active: "ACTIVE, DELEGATED",
    reserved: "RESERVED, NOT DELEGATED",
    expired: "EXPIRED",
    parked_expired: "EXPIRED, HOLD, NOT DELEGATED",
    quarantine: "QUARANTINE, NOT DELEGATED",
    hold: "HOLD, NOT DELEGATED",
    transferred_out: "TRANSFERRED OUT",
    deleted: "DELETED"
  ]

  @primary_key false

  @typedoc """
  The information about the domains as it's stored in the provider,
  we have the following data:

  - `domain` the name of the domain
  - `created_at` the date when it was created
  - `expires_at` the date when it will expire
  - `min_renew_at` the minimum date when it's possible to renew it
  - `max_renew_at` the maximum date when it's possible to renew it
  - `max_restore_at` the maximum date when it's possible to restore it
  - `status` the status of the domain, it could be one of the following ones:
    - `pending` the domain is in a temporal status, it could be move to anyone else
    - `error` the domain couldn't be processed
    - `parked` the domain was parked
    - `active` the domain is active and ready to be in use
    - `reserved` the domain was reserved
    - `expired` the domain expired
    - `parked_expired` the domain parked expired
    - `quarantine` the domain is in a grace period
    - `hold` the domain is on hold
    - `transferred_out` the domain was transferred out of Netim
    - `deleted` the domain was removed
  - `contact_owner_id` the ID of the contact owner
  - `contact_admin_id` the ID of the contact admin
  - `contact_tech_id` the ID of the contact tech
  - `contact_billing_id` the ID of the contact billing
  - `lock?` is the domain locked?
  - `whois_privacy?` is the WHOIS privacy activated?
  - `auto_renew?` is going to be auto renewed?
  - `ns` list of NS servers
  - `auth_id` the auth ID needed for transfer the domain
  - `signed?` is the domain signed?
  - `dns4service?` has the domain DNS4Service?
  - `dns_sec` data about the domain security
  """
  typed_embedded_schema do
    field(:domain, :string, primary_key: true)
    field(:created_at, :date, source: :dateCreate)
    field(:expires_at, :date, source: :dateExpiration)
    field(:min_renew_at, :date, source: :dateMinRenew)
    field(:max_renew_at, :date, source: :dateMaxRenew)
    field(:max_restore_at, :date, source: :dateMaxRestore)
    field(:status, Ecto.Enum, values: @domain_statuses, embed_as: :dumped)
    field(:contact_owner_id, :string, source: :idOwner)
    field(:contact_admin_id, :string, source: :idAdmin)
    field(:contact_tech_id, :string, source: :idTech)
    field(:contact_billing_id, :string, source: :idBilling)

    field(:lock?, Ecto.Enum,
      values: [true: 1, false: 0],
      source: :domainIsLock,
      embed_as: :dumped
    )

    field(:whois_privacy?, Ecto.Enum,
      values: [true: 1, false: 0],
      source: :whoisPrivacy,
      embed_as: :dumped
    )

    field(:auto_renew?, Ecto.Enum,
      values: [true: 1, false: 0],
      source: :autoRenew,
      embed_as: :dumped
    )

    field(:ns, {:array, :string})
    field(:auth_id, :string, source: :authID)
    field(:signed?, Ecto.Enum, values: [true: 1, false: 0], source: :IsSigned, embed_as: :dumped)

    field(:dns4service?, Ecto.Enum,
      values: [true: 1, false: 0],
      source: :HasDNS4Service,
      embed_as: :dumped
    )

    field(:dns_sec, :map)
  end

  @doc """
  Get the info for a specified domain.

  ### See also
  * [Netim SOAP `domainInfo`](https://support.netim.com/en/wiki/domaininfo/)
  """
  @spec info(String.t()) :: t() | nil
  def info(domain), do: Session.transaction(&info(&1, domain))

  @doc """
  Same as `info/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainInfo`](https://support.netim.com/en/wiki/domaininfo/)
  """
  @spec info(String.t(), String.t()) :: t() | nil
  def info(id_session, domain) do
    "domainInfo"
    |> NetimSoap.base([id_session, domain])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"return" => return}} ->
        Netim.Helpers.load(__MODULE__, return)

      error ->
        Logger.error("cannot get domain info: #{inspect(error)}")
        nil
    end
  end

  @doc """
  Check domain given the name. It gives us information about if we can
  buy the domain and other information depending on the TLD and the
  domain.

  ### See also
  * [Netim SOAP `domainCheck`](https://support.netim.com/en/wiki/domaincheck/)
  """
  @spec check(String.t()) :: DomainCheck.t() | Fault.t()
  def check(domain), do: Session.transaction(&check(&1, domain))

  @doc """
  Same as `check/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainCheck`](https://support.netim.com/en/wiki/domaincheck/)
  """
  def check(id_session, domain) do
    "domainCheck"
    |> NetimSoap.base([id_session, domain])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"domainCheckResponseReturn" => [result]}} ->
        DomainCheck.cast(result)

      {:error, reason} ->
        fault = Ecto.embedded_load(Fault, reason, :json)
        Logger.error("cannot check domain availability: #{fault.message}")
        fault
    end
  end

  @doc """
  Tell us if there's a claim on the domain name or not.

  ### See also
  * [Netim SOAP `queryDomainClaim`](https://support.netim.com/en/wiki/querydomainclaim/)
  """
  @spec claim?(String.t()) :: boolean() | nil
  def claim?(domain), do: Session.transaction(&claim?(&1, domain))

  @doc """
  Same as `claim?/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `queryDomainClaim`](https://support.netim.com/en/wiki/querydomainclaim/)
  """
  @spec claim?(String.t(), String.t()) :: boolean() | nil
  def claim?(id_session, domain) do
    "queryDomainClaim"
    |> NetimSoap.base([id_session, domain])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"queryDomainClaimReturn" => 0}} ->
        false

      {:ok, %{"queryDomainClaimReturn" => 1}} ->
        true

      error ->
        Logger.error("cannot check domain claim: #{inspect(error)}")
        nil
    end
  end

  @doc """
  Retrieve the WHOIS information for the specified domain.

  ### See also
  * [Netim SOAP `domainWhois`](https://support.netim.com/en/wiki/domainwhois/)
  """
  @spec whois(String.t()) :: Whois.Record.t() | nil
  def whois(domain), do: Session.transaction(&whois(&1, domain))

  @doc """
  Same as `whois/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainWhois`](https://support.netim.com/en/wiki/domainwhois/)
  """
  @spec whois(String.t(), String.t()) :: Whois.Record.t() | nil
  def whois(id_session, domain) do
    "domainWhois"
    |> NetimSoap.base([id_session, domain])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"strWhois" => whois}} ->
        Whois.Record.parse(whois)

      error ->
        Logger.error("cannot get whois for domain: #{inspect(error)}")
        nil
    end
  end

  @doc """
  Create a domain. It register the domain if that's possible.

  It's possible to use a preconfigured template for DNS therefore,
  it let us to provide an empty list for `ns`.

  ### See also
  * [Netim SOAP `domainCreate`](https://support.netim.com/en/wiki/domaincreate/)
  """
  @spec create(String.t(), [String.t()], [String.t()], pos_integer()) ::
          Operation.t() | nil

  @spec create(String.t(), [String.t()], [String.t()], pos_integer(), String.t() | nil) ::
          Operation.t() | nil
  def create(domain, contacts, ns, duration, template_dns \\ nil) do
    Session.transaction(&create(&1, domain, contacts, ns, duration, template_dns))
  end

  @doc """
  Same as `create/5` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainCreate`](https://support.netim.com/en/wiki/domaincreate/)
  """
  def create(_id_session, _domain, contacts, _ns, _duration, _template_dns)
      when not is_list(contacts) or length(contacts) != 4 do
    {:error, :contacts}
  end

  def create(_id_session, _domain, _contacts, ns, _duration, nil)
      when not is_list(ns) or length(ns) < 2 do
    {:error, :ns}
  end

  def create(id_session, domain, contacts, ns, duration, template_dns) when length(ns) > 5 do
    create(id_session, domain, contacts, Enum.slice(ns, 0..4), duration, template_dns)
  end

  def create(id_session, domain, contacts, ns, duration, template_dns) when length(ns) in 0..4 do
    ns = ns ++ List.duplicate(nil, 5 - length(ns))
    create(id_session, domain, contacts, ns, duration, template_dns)
  end

  def create(id_session, domain, contacts, ns, duration, template_dns) do
    "domainCreate"
    |> NetimSoap.base([id_session, domain] ++ contacts ++ ns ++ [duration, template_dns])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Transfer your domain from another provider to Netim.

  ### See also
  * [Netim SOAP `domainTransferIn`](https://support.netim.com/en/wiki/domaintransferin/)
  """
  def transfer_in(domain, auth_id, contacts, ns) do
    Session.transaction(&transfer_in(&1, domain, auth_id, contacts, ns))
  end

  @doc """
  Same as `transfer_in/4` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainTransferIn`](https://support.netim.com/en/wiki/domaintransferin/)
  """
  def transfer_in(id_session, domain, auth_id, contacts, ns) do
    "domainTransferIn"
    |> NetimSoap.base([id_session, domain, auth_id] ++ contacts ++ ns)
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Perform an internal transfer to move the domain from another reseller of
  Netim to our reseller account.

  ### See also
  * [Netim SOAP `domainInternalTransfer`](https://support.netim.com/en/wiki/domaininternaltransfer/)
  """
  def internal_transfer(domain, auth_id, contacts, ns) do
    Session.transaction(&internal_transfer(&1, domain, auth_id, contacts, ns))
  end

  @doc """
  Same as `internal_transfer/4` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainInternalTransfer`](https://support.netim.com/en/wiki/domaininternaltransfer/)
  """
  def internal_transfer(id_session, domain, auth_id, contacts, ns) do
    "domainInternalTransfer"
    |> NetimSoap.base([id_session, domain, auth_id] ++ contacts ++ ns)
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Renew the domain passed as first parameter for the indicated duration
  in years.

  ### See also
  * [Netim SOAP `domainRenew`](https://support.netim.com/en/wiki/domainrenew/)
  """
  def renew(domain, duration) do
    Session.transaction(&renew(&1, domain, duration))
  end

  @doc """
  Same as `renew/2` but adding the session ID. Check `Netim.Session` for
  further information.

  ### See also
  * [Netim SOAP `domainRenew`](https://support.netim.com/en/wiki/domainrenew/)
  """
  def renew(id_session, domain, duration) do
    "domainRenew"
    |> NetimSoap.base([id_session, domain, duration])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Restore a domain name in quarantine / redemption status

  ### See also
  * [Netim SOAP `domainRestore`](https://support.netim.com/en/wiki/domainrestore/)
  """
  def restore(domain) do
    Session.transaction(&restore(&1, domain))
  end

  @doc """
  Same as `restore/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `domainRestore`](https://support.netim.com/en/wiki/domainrestore/)
  """
  def restore(id_session, domain) do
    "domainRestore"
    |> NetimSoap.base([id_session, domain])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Lock domain for avoiding transfer to another domain.

  ### See also
  * [Netim SOAP `domainSetPreference`](https://support.netim.com/en/wiki/domainsetpreference/)
  """
  def lock(domain) do
    set_preference(domain, "registrar_lock", "1")
  end

  @doc """
  Unlock domain for transfer it to another domain.

  ### See also
  * [Netim SOAP `domainSetPreference`](https://support.netim.com/en/wiki/domainsetpreference/)
  """
  def unlock(domain) do
    set_preference(domain, "registrar_lock", "0")
  end

  @doc """
  Set a preference for the domain. It could be:

  - `registrar_lock`
  - `note`
  - `tag`
  - `to_be_renewed`
  - `whois_privacy`

  ### See also
  * [Netim SOAP `domainSetPreference`](https://support.netim.com/en/wiki/domainsetpreference/)
  """
  def set_preference(domain, key, value) do
    Session.transaction(&set_preference(&1, domain, key, value))
  end

  def set_preference(id_session, domain, key, value) do
    "domainSetPreference"
    |> NetimSoap.base([id_session, domain, key, value])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @authid_recipients %{reseller: 0, registrant: 1, none: 2}

  @doc """
  Asks for a new auth code (EPP) to transfer `domain` away, choosing who gets it by email: `:reseller`, `:registrant`
  or `:none`. Every request generates a new code, and some registries send it to the registrant themselves.

  ### See also
  * [Netim SOAP `domainAuthID`](https://support.netim.com/en/docs/api-soap-3-0/domain-names/send-authid)
  """
  @spec auth_id(String.t(), :reseller | :registrant | :none) :: Operation.t() | Fault.t()
  def auth_id(domain, send_to), do: Session.transaction(&auth_id(&1, domain, send_to))

  @doc """
  Same as `auth_id/2` but adding the session ID. Check `Netim.Session`
  for further information.
  """
  def auth_id(id_session, domain, send_to) when is_map_key(@authid_recipients, send_to) do
    "domainAuthID"
    |> NetimSoap.base([id_session, domain, Map.fetch!(@authid_recipients, send_to)])
    |> NetimSoap.request()
    |> case do
      # The operation type is listed as `domainAuthid`, whatever casing the answer uses.
      {:ok, %{"return" => operation}} ->
        return_or_fault({:ok, %{"return" => %{operation | "TYPE" => "domainAuthid"}}})

      error ->
        return_or_fault(error)
    end
  end

  @doc """
  List all of the domains.

  We can provide optionally a parameter for the criteria.
  For the `filter` you can use `*` (wildcard), i.e. `*.com`

  ### See also
  * [Netim SOAP `queryDomainList`](https://support.netim.com/en/wiki/querydomainlist/)
  """
  @spec list() :: [DomainList.t()] | nil
  @spec list(String.t() | nil) :: [DomainList.t()] | nil
  def list(filter \\ nil), do: Session.transaction(&list(&1, filter))

  @doc """
  Same as `list/1` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `queryDomainList`](https://support.netim.com/en/wiki/querydomainlist/)
  """
  @spec list(String.t(), String.t() | nil) :: [DomainList.t()] | nil
  def list(id_session, filter) do
    "queryDomainList"
    |> NetimSoap.base([id_session, filter])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"queryDomainListReturn" => return}} ->
        Enum.map(return, &DomainList.cast/1)

      error ->
        Logger.error("cannot list domains: #{inspect(error)}")
        nil
    end
  end

  @doc """
  Get the price of a specific domain. It is useful because the domain
  could be in grace period or it could be a premium domain.

  In some circumstances the provider could require us to ask the price passing
  first the auth ID, it could be needed for a domain that's going to be
  transferred.

  ### See also
  * [Netim SOAP `queryDomainPrice`](https://support.netim.com/en/wiki/querydomainprice/)
  """
  @spec price(String.t()) :: DomainPrice.t() | nil
  @spec price(String.t(), String.t() | nil) :: DomainPrice.t() | nil
  def price(domain, auth_id \\ nil), do: Session.transaction(&price(&1, domain, auth_id))

  @doc """
  Same as `price/2` but adding the session ID. Check `Netim.Session`
  for further information.

  ### See also
  * [Netim SOAP `queryDomainPrice`](https://support.netim.com/en/wiki/querydomainprice/)
  """
  @spec price(String.t(), String.t(), String.t() | nil) :: DomainPrice.t() | nil
  def price(id_session, domain, auth_id) do
    "queryDomainPrice"
    |> NetimSoap.base([id_session, domain, auth_id])
    |> NetimSoap.request()
    |> case do
      {:ok, %{"queryDomainPriceReturn" => return}} ->
        return
        |> Map.put(:domain, domain)
        |> DomainPrice.cast()

      error ->
        Logger.error("cannot retrieve price for #{domain}: #{inspect(error)}")
        nil
    end
  end

  @doc """
  Delete a domain given as a parameter. The first parameter is letting us
  to define a session ID. Check `Netim.Session` for further information.

  The third parameter is giving us the possibility of when we are going to
  perform the removing of the domain. By default, and at this moment only
  it's possible to indicate `"NOW"`.

  ### See also
  * [Netim SOAP `domainDelete`](https://support.netim.com/en/wiki/domaindelete/)
  """
  @spec delete(String.t()) :: Operation.t() | Fault.t()
  @spec delete(String.t() | nil, String.t()) :: Operation.t() | Fault.t()
  @spec delete(String.t() | nil, String.t(), String.t()) :: Operation.t() | Fault.t()
  def delete(id_session \\ nil, domain, type \\ "NOW")

  def delete(nil, domain, type) do
    Session.transaction(&delete(&1, domain, type))
  end

  def delete(id_session, domain, type) do
    "domainDelete"
    |> NetimSoap.base([id_session, domain, type])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  @doc """
  Change DNS or nameservers.

  ### See also
  * [Netim SOAP `domainChangeDNS`](https://support.netim.com/en/wiki/domainchangedns/)
  """
  @spec change_dns(String.t(), [String.t()]) :: Operation.t() | Fault.t()
  @spec change_dns(String.t() | nil, String.t(), [String.t()]) :: Operation.t() | Fault.t()
  def change_dns(id_session \\ nil, domain, nameservers)

  def change_dns(nil, domain, nameservers) do
    Session.transaction(&change_dns(&1, domain, nameservers))
  end

  def change_dns(_id_session, _domain, ns) when length(ns) < 2, do: {:error, :ns}

  def change_dns(id_session, domain, ns) when length(ns) > 5 do
    change_dns(id_session, domain, Enum.slice(ns, 0..4))
  end

  def change_dns(id_session, domain, ns) when length(ns) in 0..4 do
    change_dns(id_session, domain, ns ++ List.duplicate(nil, 5 - length(ns)))
  end

  def change_dns(id_session, domain, nameservers) do
    "domainChangeDNS"
    |> NetimSoap.base([id_session, domain | nameservers])
    |> NetimSoap.request()
    |> return_or_fault()
  end

  defp return_or_fault({:ok, %{"return" => operation}}) do
    Ecto.embedded_load(Operation, operation, :json)
  end

  # A fault is the registrar refusing: it is a `Netim.Fault`. Anything else (the connection, the time limit, an HTTP
  # error) is returned as `{:error, reason}`, because it does not say whether the request was carried out.
  defp return_or_fault({:error, %{"faultcode" => _} = fault}) do
    Ecto.embedded_load(Fault, fault, :json)
  end

  defp return_or_fault({:error, _reason} = error), do: error
end
