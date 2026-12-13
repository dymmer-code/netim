defmodule Netim.Operation.Pending do
  @moduledoc """
  An operation that is still pending at Netim, as `queryOpePending` lists it. It has
  its own field names, unlike the answer of `queryOpe` (see `Netim.Operation`), and
  every value comes as a string.

  - `id` the ID of the operation.
  - `type` the code of the operation (`"domainRenew"`, `"domainTransferIn"`...), kept
    as Netim gives it because the list may carry codes that `Netim.Operation` does not
    know.
  - `created_at` when it was requested, in Netim's own time (it carries no zone).
  - `data` what the operation is about: for the operations of a domain, its name.
  """

  defstruct [:id, :type, :created_at, :data]

  @type t() :: %__MODULE__{
          id: integer() | nil,
          type: String.t() | nil,
          created_at: NaiveDateTime.t() | nil,
          data: String.t() | nil
        }

  @doc """
  Builds the operation from one item of the `queryOpePending` answer.
  """
  @spec cast(map()) :: t()
  def cast(item) when is_map(item) do
    %__MODULE__{
      id: to_integer(item["id_ope"]),
      type: item["code_ope"],
      created_at: to_datetime(item["date_ope"]),
      data: item["data_ope"]
    }
  end

  defp to_integer(value) when is_integer(value), do: value

  defp to_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp to_integer(_value), do: nil

  defp to_datetime(value) when is_binary(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, datetime} -> datetime
      _ -> nil
    end
  end

  defp to_datetime(_value), do: nil
end
