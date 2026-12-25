defmodule Speechwave.DbBackupHelpers do
  @moduledoc """
  Points `Speechwave.DbBackup` at fake storage for one test.

  Only for tests with `async: false`: it changes application config, which
  every test shares.
  """
  alias Speechwave.DbBackup

  @doc """
  Configures fake storage and undoes it when the test ends. Uploads go to the
  `Req.Test` stub named `Speechwave.DbBackup`, with retries turned off so that a
  failing upload fails at once.
  """
  def use_fake_storage(tmp_dir) do
    original = Application.fetch_env!(:speechwave, DbBackup)

    Application.put_env(:speechwave, DbBackup,
      storage: [
        url: "http://storage.test",
        bucket: "bucket",
        access_key_id: "key",
        secret_access_key: "secret"
      ],
      req_options: [plug: {Req.Test, DbBackup}, retry: false],
      tmp_dir: tmp_dir
    )

    ExUnit.Callbacks.on_exit(fn -> Application.put_env(:speechwave, DbBackup, original) end)
  end

  @doc "Lets the backup process use the test's HTTP stub, until the test ends."
  def share_http_stub(context) do
    Req.Test.set_req_test_to_shared(context)
    ExUnit.Callbacks.on_exit(fn -> Req.Test.set_req_test_to_private(context) end)
  end
end
