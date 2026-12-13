defmodule Netim.Soap do
  @moduledoc """
  Documentation for `Netim`.
  """

  @namespace "urn:DRS"

  @doc """
  Create the base SOAP request for Netim. We provide the name of the method
  to be called and the list of arguments.
  """
  @spec base(String.t(), [any()]) :: Pompa.t()
  def base(method, args) do
    method
    |> Pompa.new(args, @namespace)
    |> Pompa.set_soap_action(method)
  end

  @doc """
  Perform the SOAP call. It requires a populated SOAP struct.
  """
  @spec request(Pompa.t()) :: {:ok, map() | [term()]} | {:error, any()}
  def request(soap) do
    url = Application.get_env(:netim, :url)
    Pompa.Client.request(url, soap, http_opts: Application.get_env(:netim, :http_opts, []))
  end
end
