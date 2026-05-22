-module(whatsapp_sup).
-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    SupFlags = #{
        strategy => one_for_one,
        intensity => 10,
        period => 60
    },
    Children = [
        #{
            id => whatsapp_user_server,
            start => {whatsapp_user_server, start_link, []},
            restart => permanent,
            type => worker
        },
        #{
            id => whatsapp_chat_server,
            start => {whatsapp_chat_server, start_link, []},
            restart => permanent,
            type => worker
        }
    ],
    {ok, {SupFlags, Children}}.
