-module(narada_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    {ok, Port} = application:get_env(narada, port),
    Dispatch = cowboy_router:compile([
        {'_', [
            {"/ws", narada_ws_handler, []},
            {"/api/users", narada_api_handler, []},
            {"/", cowboy_static, {priv_file, narada, "static/index.html"}},
            {"/static/[...]", cowboy_static, {priv_dir, narada, "static"}}
        ]}
    ]),
    {ok, _} = cowboy:start_clear(
        http_listener,
        [{port, Port}],
        #{env => #{dispatch => Dispatch}}
    ),
    io:format("~n=== Narada started on http://localhost:~p ===~n~n", [Port]),
    narada_sup:start_link().

stop(_State) ->
    cowboy:stop_listener(http_listener),
    ok.
