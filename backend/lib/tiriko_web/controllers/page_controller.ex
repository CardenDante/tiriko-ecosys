defmodule TirikoWeb.PageController do
  use TirikoWeb, :controller

  alias Tiriko.Settings

  # Public home page. Staff and customers sign in from here.
  def home(conn, _params) do
    render(conn, :home,
      page_title: "Clean water, metered and paid by M-Pesa",
      business_name: Settings.get("business_name"),
      paybill: Settings.get("paybill_number")
    )
  end
end
