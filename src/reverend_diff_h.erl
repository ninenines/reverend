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

-module(reverend_diff_h).

-export([init/2]).

init(Req0, View) ->
	Req = case reverend_app:foreign_request(Req0) of
		true ->
			cowboy_req:reply(400, #{}, <<>>, Req0);
		false ->
			case reverend_git:repos() of
				error ->
					setup(Req0);
				{ok, _} ->
					Name = cowboy_req:binding(name, Req0),
					case reverend_git:repo(Name) of
						error ->
							cowboy_req:reply(404, #{}, <<>>, Req0);
						{ok, Repo} ->
							show(Req0, Name, Repo, View)
					end
			end
	end,
	{ok, Req, View}.

setup(Req) ->
	{ok, Body} = commits_dtl:render([
		{configured, false},
		{projects, []}
	]),
	cowboy_req:reply(200, html(), Body, Req).

show(Req, Name, Repo, commit) ->
	case reverend_git:resolve(Repo, cowboy_req:binding(sha, Req)) of
		{ok, Sha} ->
			commit(Req, Name, Repo, Sha);
		error ->
			cowboy_req:reply(404, #{}, <<>>, Req)
	end;
show(Req, Name, Repo, branch) ->
	case {reverend_git:base(Repo), reverend_git:head(Repo)} of
		{{ok, Base}, {ok, Head}} ->
			page(Req, Name, Repo, Base, Head,
				<<"All changes">>, branch_return(Name), branch);
		_ ->
			cowboy_req:reply(400, #{}, <<>>, Req)
	end.

commit(Req, Name, Repo, Sha) ->
	{ok, Subject} = subject(Repo, Sha),
	page(Req, Name, Repo, reverend_git:old_rev(Repo, Sha), Sha, Subject,
		commit_return(Name, Sha), Sha).

page(Req, Name, Repo, Old, New, Title, Return, Here) ->
	case reverend_h:nav(Name, Repo, Here) of
		error ->
			cowboy_req:reply(400, #{}, <<>>, Req);
		{ok, Nav} ->
			case reverend_git:diff(Repo, Old, New) of
				{ok, Diff} ->
					Body = reverend_diff:render(Repo, Old, New, Diff, #{
						name => Name,
						return => Return,
						token => comment_token(),
						notes => reverend_comments:list()
					}),
					{ok, Page} = diff_dtl:render([
						{title, Title},
						{diff, Body}
						|Nav
					]),
					cowboy_req:reply(200, html(), Page, Req);
				error ->
					cowboy_req:reply(400, #{}, <<>>, Req)
			end
	end.

subject(Repo, Sha) ->
	case reverend_git:subject(Repo, Sha) of
		{ok, Subject} ->
			{ok, Subject};
		error ->
			{ok, Sha}
	end.

html() ->
	#{
		<<"content-type">> => <<"text/html; charset=utf-8">>,
		<<"content-security-policy">> => <<"frame-ancestors 'none'">>
	}.

comment_token() ->
	{ok, Token} = application:get_env(reverend, comment_token),
	Token.

branch_return(Name) ->
	<<"/", Name/binary, "/branch">>.

commit_return(Name, Sha) ->
	<<"/", Name/binary, "/commit/", Sha/binary>>.
