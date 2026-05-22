-module(whatsapp_chat_server).
-behaviour(gen_server).

-export([start_link/0]).
-export([send_message/4, get_chat_history/2, get_chat_history/3,
         create_group/3, add_to_group/2, remove_from_group/2,
         get_group/1, list_user_groups/1, send_group_message/3,
         get_group_history/1, get_group_history/2,
         get_user_chats/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-record(message, {
    id :: binary(),
    from :: binary(),
    to :: binary(),
    content :: binary(),
    timestamp :: integer(),
    type = text :: text | image | file,
    status = sent :: sent | delivered | read
}).

-record(group, {
    id :: binary(),
    name :: binary(),
    creator :: binary(),
    members :: [binary()],
    created_at :: integer()
}).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

send_message(From, To, Content, Type) ->
    gen_server:call(?MODULE, {send_message, From, To, Content, Type}).

get_chat_history(User1, User2) ->
    get_chat_history(User1, User2, 50).

get_chat_history(User1, User2, Limit) ->
    gen_server:call(?MODULE, {get_chat_history, User1, User2, Limit}).

create_group(Name, Creator, Members) ->
    gen_server:call(?MODULE, {create_group, Name, Creator, Members}).

add_to_group(GroupId, Username) ->
    gen_server:call(?MODULE, {add_to_group, GroupId, Username}).

remove_from_group(GroupId, Username) ->
    gen_server:call(?MODULE, {remove_from_group, GroupId, Username}).

get_group(GroupId) ->
    gen_server:call(?MODULE, {get_group, GroupId}).

list_user_groups(Username) ->
    gen_server:call(?MODULE, {list_user_groups, Username}).

send_group_message(GroupId, From, Content) ->
    gen_server:call(?MODULE, {send_group_message, GroupId, From, Content}).

get_group_history(GroupId) ->
    get_group_history(GroupId, 50).

get_group_history(GroupId, Limit) ->
    gen_server:call(?MODULE, {get_group_history, GroupId, Limit}).

get_user_chats(Username) ->
    gen_server:call(?MODULE, {get_user_chats, Username}).

%% gen_server callbacks

init([]) ->
    ets:new(messages, [bag, named_table, {keypos, #message.id}]),
    ets:new(groups, [set, named_table, {keypos, #group.id}]),
    ets:new(group_messages, [bag, named_table]),
    {ok, #{}}.

handle_call({send_message, From, To, Content, Type}, _From, State) ->
    MsgId = generate_id(),
    Msg = #message{
        id = MsgId,
        from = From,
        to = To,
        content = Content,
        timestamp = erlang:system_time(millisecond),
        type = Type,
        status = sent
    },
    ChatKey = chat_key(From, To),
    ets:insert(messages, {ChatKey, Msg}),
    deliver_message(To, Msg),
    MsgMap = message_to_map(Msg),
    {reply, {ok, MsgMap}, State};

handle_call({get_chat_history, User1, User2, Limit}, _From, State) ->
    ChatKey = chat_key(User1, User2),
    AllMsgs = case ets:lookup(messages, ChatKey) of
        [] -> [];
        Records -> [M || {_, M} <- Records]
    end,
    Sorted = lists:sort(fun(A, B) -> A#message.timestamp =< B#message.timestamp end, AllMsgs),
    Limited = lists:sublist(Sorted, max(1, length(Sorted) - Limit + 1), Limit),
    MsgMaps = [message_to_map(M) || M <- Limited],
    {reply, {ok, MsgMaps}, State};

handle_call({create_group, Name, Creator, Members}, _From, State) ->
    GroupId = generate_id(),
    AllMembers = lists:usort([Creator | Members]),
    Group = #group{
        id = GroupId,
        name = Name,
        creator = Creator,
        members = AllMembers,
        created_at = erlang:system_time(second)
    },
    ets:insert(groups, Group),
    GroupMap = group_to_map(Group),
    lists:foreach(fun(Member) ->
        notify_user(Member, #{
            type => <<"group_created">>,
            group => GroupMap
        })
    end, AllMembers),
    {reply, {ok, GroupMap}, State};

handle_call({add_to_group, GroupId, Username}, _From, State) ->
    case ets:lookup(groups, GroupId) of
        [Group] ->
            NewMembers = lists:usort([Username | Group#group.members]),
            UpdatedGroup = Group#group{members = NewMembers},
            ets:insert(groups, UpdatedGroup),
            {reply, {ok, group_to_map(UpdatedGroup)}, State};
        [] ->
            {reply, {error, group_not_found}, State}
    end;

handle_call({remove_from_group, GroupId, Username}, _From, State) ->
    case ets:lookup(groups, GroupId) of
        [Group] ->
            NewMembers = lists:delete(Username, Group#group.members),
            UpdatedGroup = Group#group{members = NewMembers},
            ets:insert(groups, UpdatedGroup),
            {reply, {ok, group_to_map(UpdatedGroup)}, State};
        [] ->
            {reply, {error, group_not_found}, State}
    end;

handle_call({get_group, GroupId}, _From, State) ->
    case ets:lookup(groups, GroupId) of
        [Group] ->
            {reply, {ok, group_to_map(Group)}, State};
        [] ->
            {reply, {error, not_found}, State}
    end;

handle_call({list_user_groups, Username}, _From, State) ->
    AllGroups = ets:tab2list(groups),
    UserGroups = [group_to_map(G) || G <- AllGroups,
                  lists:member(Username, G#group.members)],
    {reply, {ok, UserGroups}, State};

handle_call({send_group_message, GroupId, From, Content}, _From, State) ->
    case ets:lookup(groups, GroupId) of
        [Group] ->
            MsgId = generate_id(),
            Msg = #message{
                id = MsgId,
                from = From,
                to = GroupId,
                content = Content,
                timestamp = erlang:system_time(millisecond),
                type = text,
                status = sent
            },
            ets:insert(group_messages, {GroupId, Msg}),
            MsgMap = message_to_map(Msg),
            lists:foreach(fun(Member) ->
                case Member of
                    From -> ok;
                    _ ->
                        notify_user(Member, #{
                            type => <<"group_message">>,
                            group_id => GroupId,
                            group_name => Group#group.name,
                            message => MsgMap
                        })
                end
            end, Group#group.members),
            {reply, {ok, MsgMap}, State};
        [] ->
            {reply, {error, group_not_found}, State}
    end;

handle_call({get_group_history, GroupId, Limit}, _From, State) ->
    AllMsgs = case ets:lookup(group_messages, GroupId) of
        [] -> [];
        Records -> [M || {_, M} <- Records]
    end,
    Sorted = lists:sort(fun(A, B) -> A#message.timestamp =< B#message.timestamp end, AllMsgs),
    Limited = lists:sublist(Sorted, max(1, length(Sorted) - Limit + 1), Limit),
    MsgMaps = [message_to_map(M) || M <- Limited],
    {reply, {ok, MsgMaps}, State};

handle_call({get_user_chats, Username}, _From, State) ->
    AllMsgs = ets:tab2list(messages),
    UserMsgs = [{Key, M} || {Key, M} <- AllMsgs,
                M#message.from =:= Username orelse M#message.to =:= Username],
    ChatPartners = lists:usort([
        case M#message.from of
            Username -> M#message.to;
            Other -> Other
        end || {_, M} <- UserMsgs
    ]),
    Chats = lists:map(fun(Partner) ->
        ChatKey = chat_key(Username, Partner),
        PartnerMsgs = [M || {K, M} <- AllMsgs, K =:= ChatKey],
        LastMsg = case PartnerMsgs of
            [] -> null;
            _ ->
                Sorted = lists:sort(fun(A, B) ->
                    A#message.timestamp >= B#message.timestamp
                end, PartnerMsgs),
                message_to_map(hd(Sorted))
        end,
        #{partner => Partner, last_message => LastMsg}
    end, ChatPartners),
    {reply, {ok, Chats}, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

%% Internal functions

chat_key(User1, User2) ->
    case User1 < User2 of
        true -> {User1, User2};
        false -> {User2, User1}
    end.

generate_id() ->
    Bytes = crypto:strong_rand_bytes(16),
    list_to_binary(lists:flatten(
        [io_lib:format("~2.16.0b", [B]) || <<B>> <= Bytes]
    )).

message_to_map(#message{id = Id, from = From, to = To, content = Content,
                         timestamp = Ts, type = Type, status = Status}) ->
    #{
        id => Id,
        from => From,
        to => To,
        content => Content,
        timestamp => Ts,
        type => atom_to_binary(Type, utf8),
        status => atom_to_binary(Status, utf8)
    }.

group_to_map(#group{id = Id, name = Name, creator = Creator,
                     members = Members, created_at = CreatedAt}) ->
    #{
        id => Id,
        name => Name,
        creator => Creator,
        members => Members,
        created_at => CreatedAt
    }.

deliver_message(To, Msg) ->
    case whatsapp_user_server:get_ws_pid(To) of
        {ok, Pid} when is_pid(Pid) ->
            MsgMap = message_to_map(Msg),
            Payload = jsx:encode(#{type => <<"message">>, message => MsgMap}),
            Pid ! {send_ws, Payload};
        _ ->
            ok
    end.

notify_user(Username, Data) ->
    case whatsapp_user_server:get_ws_pid(Username) of
        {ok, Pid} when is_pid(Pid) ->
            Payload = jsx:encode(Data),
            Pid ! {send_ws, Payload};
        _ ->
            ok
    end.
