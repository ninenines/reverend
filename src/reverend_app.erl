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

-module(reverend_app).
-behaviour(application).

-export([start/2]).
-export([stop/1]).
-export([foreign_request/1]).

start(_Type, _Args) ->
	Dispatch = cowboy_router:compile([
		{'_', [
			{"/comments", reverend_comments_h, []},
			{"/:name/commit/:sha", reverend_diff_h, commit},
			{"/:name/branch", reverend_diff_h, branch},
			{"/:name", reverend_h, project},
			{"/", reverend_h, index}
		]}
	]),
	{ok, Port} = application:get_env(reverend, port),
	Token = binary:encode_hex(crypto:strong_rand_bytes(16)),
	ok = application:set_env(reverend, comment_token, Token),
	{ok, _} = cowboy:start_clear(http, [
		{port, Port},
		{ip, {127,0,0,1}}
	], #{
		env => #{dispatch => Dispatch}
	}),
	reverend_sup:start_link().

stop(_State) ->
	ok = cowboy:stop_listener(http).

%% The listener is loopback. A request whose authority is some other
%% name is not this server, even when that name resolves here.
foreign_request(Req) ->
	case cowboy_req:header(<<"sec-fetch-site">>, Req) of
		<<"cross-site">> ->
			true;
		_ ->
			not local_authority(Req)
	end.

local_authority(Req) ->
	{_, Port} = cowboy_req:sock(Req),
	case cowboy_req:header(<<"host">>, Req) of
		undefined ->
			false;
		Host ->
			lists:member(Host, authorities(Port)) andalso
				case cowboy_req:header(<<"origin">>, Req) of
					undefined ->
						true;
					Origin ->
						Origin =:= <<"http://", Host/binary>>
				end
	end.

authorities(Port) ->
	P = integer_to_binary(Port),
	WithPort = [
		<<"127.0.0.1:", P/binary>>,
		<<"localhost:", P/binary>>
	],
	%% Browsers omit the port when it is the default.
	case Port of
		80 ->
			[<<"127.0.0.1">>, <<"localhost">>|WithPort];
		_ ->
			WithPort
	end.
