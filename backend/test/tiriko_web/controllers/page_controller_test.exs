defmodule TirikoWeb.PageControllerTest do
  use TirikoWeb.ConnCase

  test "GET / goes to the back office", %{conn: conn} do
    assert redirected_to(get(conn, ~p"/")) == ~p"/admin"
  end
end
