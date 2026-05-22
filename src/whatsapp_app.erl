-module(whatsapp_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    {ok, Port} = application:get_env(whatsapp, port),
    Dispatch = cowboy_router:compile([
        {'_', [
            {"/ws", whatsapp_ws_handler, []},
            {"/api/users", whatsapp_api_handler, []},
            {"/", cowboy_static, {priv_file, whatsapp, "static/index.html"}},
            {"/static/[...]", cowboy_static, {priv_dir, whatsapp, "static"}}
        ]}
    ]),
    {ok, _} = cowboy:start_clear(
        http_listener,
        [{port, Port}],
        #{env => #{dispatch => Dispatch}}
    ),
    io:format("~n=== WhatsApp Live started on http://localhost:~p ===~n~n", [Port]),
    whatsapp_sup:start_link().

stop(_State) ->
    cowboy:stop_listener(http_listener),
    ok.
