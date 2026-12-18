%% Copyright (c) Loïc Hoguin <essen@ninenines.eu>
%%
%% Permission to use, copy, modify, and/or distribute this software for any
%% purpose with or without fee is hereby granted, provided that the above
%% copyright notice and this permission notice appear in all copies.
%%
%% THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
%% WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
%% MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
%% ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
%% WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
%% ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
%% OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

-module(reverend_comments_h).

-export([init/2]).

init(Req0, State) ->
	Req = case cowboy_req:method(Req0) of
		<<"POST">> ->
			post(Req0);
		_ ->
			cowboy_req:reply(405, #{}, <<>>, Req0)
	end,
	{ok, Req, State}.

post(Req0) ->
	case reverend_app:foreign_request(Req0) of
		true ->
			cowboy_req:reply(400, #{}, <<>>, Req0);
		false ->
			{ok, Fields, Req} = cowboy_req:read_urlencoded_body(Req0),
			save(Req, Fields)
	end.

save(Req, Fields) ->
	case field(<<"comment">>, Fields) of
		error ->
			save_new(Req, Fields);
		Id ->
			save_change(Req, Fields, Id)
	end.

save_new(Req, Fields) ->
	case comment(Fields) of
		{ok, Name, Rev, Path, Line, Text, Return} ->
			ok = reverend_comments:append(Name, Rev, Path, Line, Text),
			N = length(reverend_comments:list()),
			cowboy_req:reply(303, #{<<"location">> => location(Return, N)},
				<<>>, Req);
		error ->
			cowboy_req:reply(400, #{}, <<>>, Req)
	end.

save_change(Req, Fields, Id) ->
	case changed(Fields, Id) of
		{ok, N, Return} ->
			cowboy_req:reply(303, #{<<"location">> => location(Return, N)},
				<<>>, Req);
		error ->
			cowboy_req:reply(400, #{}, <<>>, Req)
	end.

changed(Fields, Id0) ->
	case {field(<<"token">>, Fields), line(Id0)} of
		{Token, {ok, N}} when is_binary(Token) ->
			case token() of
				Token ->
					apply_change(Fields, N);
				_ ->
					error
			end;
		_ ->
			error
	end.

apply_change(Fields, N) ->
	Return = return_to(field(<<"return">>, Fields)),
	case field(<<"delete">>, Fields) of
		<<"1">> ->
			replace_comment(N, deleted, Return);
		_ ->
			case field(<<"text">>, Fields) of
				Text when is_binary(Text), Text =/= <<>> ->
					replace_comment(N, Text, Return);
				_ ->
					error
			end
	end.

replace_comment(N, Text, Return) ->
	case reverend_comments:replace(N, Text) of
		ok ->
			{ok, N, Return};
		error ->
			error
	end.

comment(Fields) ->
	case {
		field(<<"token">>, Fields),
		field(<<"project">>, Fields),
		field(<<"commit">>, Fields),
		field(<<"path">>, Fields),
		field(<<"side">>, Fields),
		field(<<"line">>, Fields),
		field(<<"text">>, Fields),
		field(<<"return">>, Fields)
	} of
		{Token, Project, Commit, Path, Side0, Line0, Text, Return0}
				when is_binary(Token), is_binary(Project),
					is_binary(Commit), is_binary(Path),
					is_binary(Side0), is_binary(Line0),
					is_binary(Text), Text =/= <<>> ->
			case token() of
				Token ->
					case {project(Project), commit_id(Commit),
							side(Side0), line(Line0)} of
						{{ok, Name}, {ok, Rev}, {ok, _Side}, {ok, Line}} ->
							{ok, Name, Rev, Path, Line, Text, return_to(Return0)};
						_ ->
							error
					end;
				_ ->
					error
			end;
		_ ->
			error
	end.

field(Name, Fields) ->
	case lists:keyfind(Name, 1, Fields) of
		{_, Value} ->
			Value;
		false ->
			error
	end.

commit_id(Bin) ->
	case is_sha(Bin) of
		true -> {ok, string:lowercase(Bin)};
		false -> error
	end.

side(<<"old">>) -> {ok, old};
side(<<"new">>) -> {ok, new};
side(_) -> error.

line(Bin) ->
	case all_digits(Bin) of
		true when Bin =/= <<>> ->
			case binary_to_integer(Bin) of
				N when N > 0 -> {ok, N};
				_ -> error
			end;
		_ ->
			error
	end.

all_digits(<<>>) ->
	true;
all_digits(<<C, Rest/binary>>) when C >= $0, C =< $9 ->
	all_digits(Rest);
all_digits(_) ->
	false.

is_sha(Bin) ->
	Size = byte_size(Bin),
	Size >= 4 andalso Size =< 40 andalso all_hex(Bin).

all_hex(<<>>) ->
	true;
all_hex(<<C, Rest/binary>>)
		when C >= $0, C =< $9; C >= $a, C =< $f; C >= $A, C =< $F ->
	all_hex(Rest);
all_hex(_) ->
	false.

location(Return, N) ->
	<<Return/binary, "#comment-", (integer_to_binary(N))/binary>>.

project(Name) ->
	case reverend_git:repo(Name) of
		{ok, _} ->
			{ok, Name};
		error ->
			error
	end.

return_to(Return) ->
	case reverend_git:repos() of
		{ok, Repos} ->
			allow_return(Return, Repos);
		error ->
			<<"/">>
	end.

allow_return(<<"/", Rest/binary>>, Repos) ->
	case binary:split(Rest, <<"/">>, [global]) of
		[Name, <<"branch">>] ->
			case known(Name, Repos) of
				true ->
					<<"/", Name/binary, "/branch">>;
				false ->
					<<"/">>
			end;
		[Name, <<"commit">>, Sha] ->
			case known(Name, Repos) andalso
					is_sha(Sha) andalso byte_size(Sha) =:= 40 of
				true ->
					<<"/", Name/binary, "/commit/",
						(string:lowercase(Sha))/binary>>;
				false ->
					<<"/">>
			end;
		_ ->
			<<"/">>
	end;
allow_return(_, _) ->
	<<"/">>.

known(Name, Repos) ->
	lists:keymember(Name, 1, Repos).

token() ->
	{ok, Token} = application:get_env(reverend, comment_token),
	Token.
