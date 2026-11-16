defmodule Bonfire.Data.Identity.Email.ConfirmToken do
  @moduledoc """
  Ecto type for the emailed confirm, sign-in and reset token. The value that goes to the database is `"sha256:" <> hash`, so a read of the table (backup, SQL injection, replica) doesn't yield working links. The struct returned by an insert or update still holds the plain token (to put in the email), while a loaded row holds the stored value.

  Every dump hashes, including a value that already looks hashed, so presenting a stored value as a token never matches. Tokens stored before hashing was introduced have no prefix: see `legacy?/1` and `Bonfire.Me.Accounts.Queries.by_confirm_token/1`, which still find them by their plain value until they expire.
  """
  use Ecto.Type

  @prefix "sha256:"

  @doc "The value stored for a plain token."
  def hash(token) when is_binary(token),
    do: @prefix <> Base.url_encode64(:crypto.hash(:sha256, token), padding: false)

  @doc "The prefix that tells a hashed stored value from a plain legacy one."
  def prefix, do: @prefix

  @doc "Whether a stored value is a plain, not hashed, token."
  def legacy?(stored) when is_binary(stored), do: not String.starts_with?(stored, @prefix)
  def legacy?(_), do: false

  @impl true
  def type, do: :string

  @impl true
  def cast(token) when is_binary(token), do: {:ok, token}
  def cast(_), do: :error

  @impl true
  def dump(token) when is_binary(token), do: {:ok, hash(token)}
  def dump(_), do: :error

  @impl true
  def load(stored) when is_binary(stored), do: {:ok, stored}
  def load(_), do: :error
end
