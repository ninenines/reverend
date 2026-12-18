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

-module(reverend_h).

-export([init/2]).
-export([nav/3]).

init(Req0, Kind) ->
	Req = case reverend_app:foreign_request(Req0) of
		true ->
			cowboy_req:reply(400, #{}, <<>>, Req0);
		false ->
			case reverend_git:repos() of
				error ->
					setup(Req0);
				{ok, Repos} when Kind =:= index ->
					home(Req0, Repos);
				{ok, _} ->
					project(Req0)
			end
	end,
	{ok, Req, Kind}.

setup(Req) ->
	{ok, Body} = commits_dtl:render([
		{configured, false},
		{projects, []}
	]),
	cowboy_req:reply(200, html(), Body, Req).

home(Req, Repos) ->
	Projects = [case project_info(Name, Path) of
		{ok, Vars} ->
			Vars;
		error ->
			[
				{read, false},
				{name, dirname(Path)}
			]
	end || {Name, Path} <- Repos],
	{ok, Body} = commits_dtl:render([
		{configured, true},
		{projects, Projects}
	]),
	cowboy_req:reply(200, html(), Body, Req).

project(Req) ->
	Name = cowboy_req:binding(name, Req),
	case reverend_git:repo(Name) of
		{ok, Repo} ->
			case project_info(Name, Repo) of
				{ok, Vars} ->
					{ok, Body} = commits_dtl:render([
						{configured, true},
						{projects, [Vars]}
					]),
					cowboy_req:reply(200, html(), Body, Req);
				error ->
					cowboy_req:reply(400, #{}, <<>>, Req)
			end;
		error ->
			cowboy_req:reply(404, #{}, <<>>, Req)
	end.

project_info(Name, Repo) ->
	case reverend_git:base(Repo) of
		{ok, Base} ->
			case reverend_git:overview(Repo, Base) of
				{ok, Info} ->
					{ok, [{read, true}|overview_vars(Name, Info)]};
				error ->
					error
			end;
		error ->
			error
	end.

%% Here is a commit sha, branch, or none.
nav(Name, Repo, Here) ->
	case reverend_git:base(Repo) of
		{ok, Base} ->
			{ok, Commits} = reverend_git:log(Repo, Base),
			{Prev, Next, Label, Short} = neighbors(Name, Commits, Here),
			{ok, [
				{branch_href, branch_href(Name)},
				{branch_here, Here =:= branch},
				{commits, [commit_var(Name, Commit, Here) || Commit <- Commits]},
				{prev_href, Prev},
				{next_href, Next},
				{label_subject, Label},
				{label_short, Short}
			]};
		error ->
			error
	end.

overview_vars(Slug, #{name := Name, branch := Branch, commits := Commits,
		files := Files, added := Added, removed := Removed}) ->
	[
		{name, Name},
		{branch, Branch},
		{count, phrase(length(Commits), <<"commit">>, <<"commits">>)},
		{files, phrase(Files, <<"file">>, <<"files">>)},
		{added, integer_to_binary(Added)},
		{removed, integer_to_binary(Removed)},
		{branch_href, branch_href(Slug)},
		{commits, [commit_row(Slug, Commit) || Commit <- Commits]}
	].

commit_row(Slug, #{sha := Sha, subject := Subject, files := Files,
		added := Added, removed := Removed}) ->
	[
		{short, binary:part(Sha, 0, 7)},
		{subject, Subject},
		{href, href(Slug, Sha)},
		{files, phrase(Files, <<"file">>, <<"files">>)},
		{added, integer_to_binary(Added)},
		{removed, integer_to_binary(Removed)}
	].

phrase(1, One, _) ->
	<<"1 ", One/binary>>;
phrase(N, _, Many) ->
	<<(integer_to_binary(N))/binary, " ", Many/binary>>.

commit_var(Slug, #{sha := Sha, subject := Subject}, Here) ->
	[
		{sha, Sha},
		{short, binary:part(Sha, 0, 7)},
		{subject, Subject},
		{href, href(Slug, Sha)},
		{here, Sha =:= Here}
	].

%% The log is oldest first. Prev is the older commit and next the newer.
neighbors(Slug, Commits, Sha) when is_binary(Sha) ->
	step(Slug, Commits, Sha, false);
neighbors(_Slug, _Commits, branch) ->
	{false, false, <<"All changes">>, false};
neighbors(_Slug, _Commits, none) ->
	{false, false, <<"Commits">>, false}.

step(Slug, [#{sha := Sha, subject := Subject}|Rest], Sha, Prev) ->
	Next = case Rest of
		[#{sha := NextSha}|_] ->
			href(Slug, NextSha);
		[] ->
			false
	end,
	{href(Slug, Prev), Next, Subject, binary:part(Sha, 0, 7)};
step(Slug, [#{sha := PrevSha}|Rest], Sha, _) ->
	step(Slug, Rest, Sha, PrevSha);
step(_Slug, [], _Sha, _Prev) ->
	{false, false, <<"Commits">>, false}.

href(_Slug, false) ->
	false;
href(Slug, Sha) ->
	<<"/", Slug/binary, "/commit/", Sha/binary>>.

branch_href(Slug) ->
	<<"/", Slug/binary, "/branch">>.

dirname(Path) when is_list(Path) ->
	list_to_binary(filename:basename(Path));
dirname(Path) when is_binary(Path) ->
	dirname(binary_to_list(Path)).

html() ->
	#{<<"content-type">> => <<"text/html; charset=utf-8">>}.
