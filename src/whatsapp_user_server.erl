-module(whatsapp_user_server).
-behaviour(gen_server).

-export([start_link/0]).
-export([register_user/2, login/2, logout/1, get_user/1, list_users/0,
         set_online/2, is_online/1, get_online_users/0,
         set_ws_pid/2, get_ws_pid/1, remove_ws_pid/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-record(user, {
    username :: binary(),
    password :: binary(),
    created_at :: integer(),
    online = false :: boolean(),
    ws_pid = undefined :: pid() | undefined
}).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

register_user(Username, Password) ->
    gen_server:call(?MODULE, {register, Username, Password}).

login(Username, Password) ->
    gen_server:call(?MODULE, {login, Username, Password}).

logout(Username) ->
    gen_server:cast(?MODULE, {logout, Username}).

get_user(Username) ->
    gen_server:call(?MODULE, {get_user, Username}).

list_users() ->
    gen_server:call(?MODULE, list_users).

set_online(Username, Status) ->
    gen_server:cast(?MODULE, {set_online, Username, Status}).

is_online(Username) ->
    gen_server:call(?MODULE, {is_online, Username}).

get_online_users() ->
    gen_server:call(?MODULE, get_online_users).

set_ws_pid(Username, Pid) ->
    gen_server:cast(?MODULE, {set_ws_pid, Username, Pid}).

get_ws_pid(Username) ->
    gen_server:call(?MODULE, {get_ws_pid, Username}).

remove_ws_pid(Username) ->
    gen_server:cast(?MODULE, {remove_ws_pid, Username}).

%% gen_server callbacks

init([]) ->
    Users = ets:new(users, [set, named_table, {keypos, #user.username}]),
    {ok, #{users => Users}}.

handle_call({register, Username, Password}, _From, State) ->
    case ets:lookup(users, Username) of
        [] ->
            User = #user{
                username = Username,
                password = Password,
                created_at = erlang:system_time(second)
            },
            ets:insert(users, User),
            {reply, {ok, Username}, State};
        [_] ->
            {reply, {error, user_exists}, State}
    end;

handle_call({login, Username, Password}, _From, State) ->
    case ets:lookup(users, Username) of
        [#user{password = Password}] ->
            {reply, {ok, Username}, State};
        [#user{}] ->
            {reply, {error, invalid_password}, State};
        [] ->
            {reply, {error, user_not_found}, State}
    end;

handle_call({get_user, Username}, _From, State) ->
    case ets:lookup(users, Username) of
        [User] ->
            {reply, {ok, User}, State};
        [] ->
            {reply, {error, not_found}, State}
    end;

handle_call(list_users, _From, State) ->
    Users = ets:tab2list(users),
    UserList = [#{
        username => U#user.username,
        online => U#user.online
    } || U <- Users],
    {reply, {ok, UserList}, State};

handle_call({is_online, Username}, _From, State) ->
    case ets:lookup(users, Username) of
        [#user{online = Online}] ->
            {reply, {ok, Online}, State};
        [] ->
            {reply, {error, not_found}, State}
    end;

handle_call(get_online_users, _From, State) ->
    Pattern = #user{username = '$1', online = true, _ = '_'},
    OnlineUsers = ets:select(users, [{Pattern, [], ['$1']}]),
    {reply, {ok, OnlineUsers}, State};

handle_call({get_ws_pid, Username}, _From, State) ->
    case ets:lookup(users, Username) of
        [#user{ws_pid = Pid}] ->
            {reply, {ok, Pid}, State};
        [] ->
            {reply, {error, not_found}, State}
    end;

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast({logout, Username}, State) ->
    case ets:lookup(users, Username) of
        [User] ->
            ets:insert(users, User#user{online = false, ws_pid = undefined});
        [] ->
            ok
    end,
    {noreply, State};

handle_cast({set_online, Username, Status}, State) ->
    case ets:lookup(users, Username) of
        [User] ->
            ets:insert(users, User#user{online = Status});
        [] ->
            ok
    end,
    {noreply, State};

handle_cast({set_ws_pid, Username, Pid}, State) ->
    case ets:lookup(users, Username) of
        [User] ->
            ets:insert(users, User#user{ws_pid = Pid, online = true});
        [] ->
            ok
    end,
    {noreply, State};

handle_cast({remove_ws_pid, Username}, State) ->
    case ets:lookup(users, Username) of
        [User] ->
            ets:insert(users, User#user{ws_pid = undefined, online = false});
        [] ->
            ok
    end,
    {noreply, State};

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.
