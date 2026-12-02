defmodule TirikoWeb.PageController do
  use TirikoWeb, :controller

  def home(conn, _params), do: redirect(conn, to: ~p"/admin")
end
