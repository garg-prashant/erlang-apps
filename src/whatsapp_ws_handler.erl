-module(whatsapp_ws_handler).
-behaviour(cowboy_websocket).

-export([init/2, websocket_init/1, websocket_handle/2,
         websocket_info/2, terminate/3]).

-record(ws_state, {
    username = undefined :: binary() | undefined,
    authenticated = false :: boolean()
}).

init(Req, _State) ->
    {cowboy_websocket, Req, #ws_state{}, #{
        idle_timeout => 600000,
        max_frame_size => 1048576
    }}.

websocket_init(State) ->
    {ok, State}.

websocket_handle({text, RawJson}, State) ->
    try jsx:decode(RawJson, [return_maps]) of
        Data ->
            handle_message(Data, State)
    catch
        _:_ ->
            Reply = jsx:encode(#{type => <<"error">>, message => <<"Invalid JSON">>}),
            {[{text, Reply}], State}
    end;
websocket_handle(_Frame, State) ->
    {ok, State}.

websocket_info({send_ws, Payload}, State) ->
    {[{text, Payload}], State};

websocket_info(_Info, State) ->
    {ok, State}.

terminate(_Reason, _Req, #ws_state{username = Username}) when Username =/= undefined ->
    whatsapp_user_server:remove_ws_pid(Username),
    broadcast_status(Username, false),
    ok;
terminate(_Reason, _Req, _State) ->
    ok.

%% Message handling

handle_message(#{<<"type">> := <<"register">>} = Data, State) ->
    Username = maps:get(<<"username">>, Data),
    Password = maps:get(<<"password">>, Data),
    case whatsapp_user_server:register_user(Username, Password) of
        {ok, _} ->
            Reply = jsx:encode(#{
                type => <<"register_success">>,
                username => Username
            }),
            {[{text, Reply}], State};
        {error, user_exists} ->
            Reply = jsx:encode(#{
                type => <<"error">>,
                message => <<"Username already taken">>
            }),
            {[{text, Reply}], State}
    end;

handle_message(#{<<"type">> := <<"login">>} = Data, State) ->
    Username = maps:get(<<"username">>, Data),
    Password = maps:get(<<"password">>, Data),
    case whatsapp_user_server:login(Username, Password) of
        {ok, _} ->
            whatsapp_user_server:set_ws_pid(Username, self()),
            broadcast_status(Username, true),
            {ok, Users} = whatsapp_user_server:list_users(),
            {ok, Groups} = whatsapp_chat_server:list_user_groups(Username),
            {ok, Chats} = whatsapp_chat_server:get_user_chats(Username),
            Reply = jsx:encode(#{
                type => <<"login_success">>,
                username => Username,
                users => Users,
                groups => Groups,
                chats => Chats
            }),
            NewState = State#ws_state{username = Username, authenticated = true},
            {[{text, Reply}], NewState};
        {error, Reason} ->
            Reply = jsx:encode(#{
                type => <<"error">>,
                message => atom_to_binary(Reason, utf8)
            }),
            {[{text, Reply}], State}
    end;

handle_message(#{<<"type">> := <<"message">>} = Data,
               #ws_state{authenticated = true, username = From} = State) ->
    To = maps:get(<<"to">>, Data),
    Content = maps:get(<<"content">>, Data),
    Type = binary_to_atom(maps:get(<<"msg_type">>, Data, <<"text">>), utf8),
    case whatsapp_chat_server:send_message(From, To, Content, Type) of
        {ok, MsgMap} ->
            Reply = jsx:encode(#{type => <<"message_sent">>, message => MsgMap}),
            {[{text, Reply}], State};
        {error, _Reason} ->
            Reply = jsx:encode(#{type => <<"error">>, message => <<"Failed to send message">>}),
            {[{text, Reply}], State}
    end;

handle_message(#{<<"type">> := <<"get_history">>} = Data,
               #ws_state{authenticated = true, username = Username} = State) ->
    Partner = maps:get(<<"partner">>, Data),
    {ok, Messages} = whatsapp_chat_server:get_chat_history(Username, Partner),
    Reply = jsx:encode(#{
        type => <<"chat_history">>,
        partner => Partner,
        messages => Messages
    }),
    {[{text, Reply}], State};

handle_message(#{<<"type">> := <<"get_users">>},
               #ws_state{authenticated = true} = State) ->
    {ok, Users} = whatsapp_user_server:list_users(),
    Reply = jsx:encode(#{type => <<"users_list">>, users => Users}),
    {[{text, Reply}], State};

handle_message(#{<<"type">> := <<"typing">>} = Data,
               #ws_state{authenticated = true, username = From} = State) ->
    To = maps:get(<<"to">>, Data),
    IsTyping = maps:get(<<"is_typing">>, Data, true),
    case whatsapp_user_server:get_ws_pid(To) of
        {ok, Pid} when is_pid(Pid) ->
            Payload = jsx:encode(#{
                type => <<"typing">>,
                from => From,
                is_typing => IsTyping
            }),
            Pid ! {send_ws, Payload};
        _ ->
            ok
    end,
    {ok, State};

handle_message(#{<<"type">> := <<"create_group">>} = Data,
               #ws_state{authenticated = true, username = Creator} = State) ->
    Name = maps:get(<<"name">>, Data),
    Members = maps:get(<<"members">>, Data, []),
    case whatsapp_chat_server:create_group(Name, Creator, Members) of
        {ok, GroupMap} ->
            Reply = jsx:encode(#{type => <<"group_created">>, group => GroupMap}),
            {[{text, Reply}], State};
        {error, _} ->
            Reply = jsx:encode(#{type => <<"error">>, message => <<"Failed to create group">>}),
            {[{text, Reply}], State}
    end;

handle_message(#{<<"type">> := <<"group_message">>} = Data,
               #ws_state{authenticated = true, username = From} = State) ->
    GroupId = maps:get(<<"group_id">>, Data),
    Content = maps:get(<<"content">>, Data),
    case whatsapp_chat_server:send_group_message(GroupId, From, Content) of
        {ok, MsgMap} ->
            Reply = jsx:encode(#{type => <<"group_message_sent">>, message => MsgMap}),
            {[{text, Reply}], State};
        {error, _} ->
            Reply = jsx:encode(#{type => <<"error">>, message => <<"Failed to send group message">>}),
            {[{text, Reply}], State}
    end;

handle_message(#{<<"type">> := <<"get_group_history">>} = Data,
               #ws_state{authenticated = true} = State) ->
    GroupId = maps:get(<<"group_id">>, Data),
    {ok, Messages} = whatsapp_chat_server:get_group_history(GroupId),
    Reply = jsx:encode(#{
        type => <<"group_history">>,
        group_id => GroupId,
        messages => Messages
    }),
    {[{text, Reply}], State};

handle_message(#{<<"type">> := <<"read_receipt">>} = Data,
               #ws_state{authenticated = true, username = From} = State) ->
    To = maps:get(<<"to">>, Data),
    MsgId = maps:get(<<"message_id">>, Data),
    case whatsapp_user_server:get_ws_pid(To) of
        {ok, Pid} when is_pid(Pid) ->
            Payload = jsx:encode(#{
                type => <<"read_receipt">>,
                from => From,
                message_id => MsgId
            }),
            Pid ! {send_ws, Payload};
        _ ->
            ok
    end,
    {ok, State};

handle_message(_Data, #ws_state{authenticated = false} = State) ->
    Reply = jsx:encode(#{type => <<"error">>, message => <<"Please login first">>}),
    {[{text, Reply}], State};

handle_message(_Data, State) ->
    Reply = jsx:encode(#{type => <<"error">>, message => <<"Unknown message type">>}),
    {[{text, Reply}], State}.

%% Internal

broadcast_status(Username, Online) ->
    {ok, Users} = whatsapp_user_server:list_users(),
    Payload = jsx:encode(#{
        type => <<"status_change">>,
        username => Username,
        online => Online
    }),
    lists:foreach(fun(#{username := U}) ->
        case U of
            Username -> ok;
            _ ->
                case whatsapp_user_server:get_ws_pid(U) of
                    {ok, Pid} when is_pid(Pid) ->
                        Pid ! {send_ws, Payload};
                    _ ->
                        ok
                end
        end
    end, Users).
