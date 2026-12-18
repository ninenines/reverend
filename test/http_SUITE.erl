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

-module(http_SUITE).

-include_lib("kernel/include/file.hrl").

-export([all/0]).
-export([init_per_suite/1]).
-export([end_per_suite/1]).
-export([commits/1]).
-export([index_stats/1]).
-export([repos/1]).
-export([commit_diff/1]).
-export([branch_diff/1]).
-export([comment/1]).
-export([comment_box/1]).
-export([revise/1]).
-export([origin_without_host/1]).
-export([foreign_host/1]).
-export([bad_commit/1]).
-export([paths/1]).
-export([git_env/1]).
-export([raw_lines/1]).
-export([asciidoc/1]).
-export([follow/1]).
-export([follow_rename/1]).
-export([follow_hunk/1]).
-export([follow_merge/1]).
-export([follow_prefix/1]).
-export([follow_side/1]).
-export([follow_main/1]).
-export([follow_join/1]).
-export([follow_byte/1]).
-export([follow_fork/1]).
-export([follow_glob/1]).
-export([follow_stored/1]).
-export([follow_range/1]).
-export([follow_often/1]).
-export([follow_kept/1]).
-export([follow_once/1]).

all() ->
	[commits, index_stats, repos, commit_diff, branch_diff, comment, comment_box,
		revise,
		origin_without_host,
		foreign_host, bad_commit, paths, git_env, raw_lines, asciidoc, follow,
		follow_rename, follow_hunk, follow_merge, follow_prefix,
		follow_side, follow_main, follow_join, follow_byte,
		follow_fork, follow_glob, follow_stored, follow_range,
		follow_often, follow_kept, follow_once].

init_per_suite(Config) ->
	Dir = "/tmp/reverend-ct-" ++ integer_to_list(erlang:unique_integer([positive])),
	ok = file:make_dir(Dir),
	Repo = filename:join(Dir, "repo"),
	ok = file:make_dir(Repo),
	ok = filelib:ensure_dir(filename:join(Repo, "src/t.erl")),
	ok = filelib:ensure_dir(filename:join(Repo, "src/dir b/c.erl")),
	ok = filelib:ensure_dir(filename:join(Repo, "a/foo.erl")),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	%% A tag named master must not hide refs/heads/master.
	git(Repo, ["tag", "master"]),
	ok = file:write_file(filename:join(Repo, "src/t.erl"),
		<<"-module(t).\n-export([f/0]).\nf() ->\n\t\"hello\nworld\".\n">>),
	ok = file:write_file(filename:join(Repo, "src/old.erl"),
		<<"keep1\ndrop this\nkeep2\n">>),
	ok = file:write_file(filename:join(Repo, "src/dir b/c.erl"), <<"same\n">>),
	ok = file:write_file(filename:join(Repo, "src/blank.erl"),
		<<"a() ->\n\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, ".gitattributes"),
		<<"*.txt diff=expand\n">>),
	ok = file:write_file(filename:join(Repo, "note.txt"), <<"aaa\nbbb\nccc\n">>),
	ok = file:write_file(filename:join(Repo, "z.erl"), <<"one\nnext\n">>),
	git(Repo, ["add", "-A"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "src/t.erl"),
		<<"-module(t).\n-export([f/0]).\nf() ->\n\t\"hello\nworld\".\ng() ->\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, "src/my file.erl"),
		<<"space() ->\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, "src/a\"b.erl"),
		<<"quot() ->\n\tok.\n">>),
	ok = file:write_file(cafe_path(Repo), <<"cafe() ->\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, "a/foo.erl"),
		<<"foo() ->\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, "src/blank.erl"),
		<<"a() ->\n\n\tok.\nb() ->\n\tok.\n">>),
	ok = file:write_file(filename:join(Repo, "note.txt"),
		<<"aaa\nBBB\nccc\nddd\n">>),
	ok = file:write_file(filename:join(Repo, "z.erl"), <<"one\nchanged\n">>),
	ok = file:write_file(filename:join(Repo, "doc.asciidoc"),
		<<"= Title\n\nThis is a sentence.\n// a comment\n",
			"include::other.asciidoc[]\n======= no\n=notitle\n">>),
	git(Repo, ["mv", "src/old.erl", "src/new.erl"]),
	ok = file:write_file(filename:join(Repo, "src/new.erl"),
		<<"keep1\nkeep2\n">>),
	git(Repo, ["mv", "src/dir b/c.erl", "src/dir b/d.erl"]),
	git(Repo, ["add", "-A"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add g"]),
	Sha = string:trim(git(Repo, ["rev-parse", "HEAD"])),
	Comments = filename:join(Dir, "comments"),
	ok = application:load(reverend),
	ok = application:set_env(reverend, port, 0),
	ok = application:set_env(reverend, repos, [{repo, Repo}]),
	ok = application:set_env(reverend, comments_file, Comments),
	{ok, _} = application:ensure_all_started(reverend),
	{ok, _} = application:ensure_all_started(inets),
	{{127,0,0,1}, Port} = ranch:get_addr(http),
	[{port, Port}, {sha, Sha}, {comments, Comments}, {dir, Dir}|Config].

end_per_suite(Config) ->
	ok = application:stop(reverend),
	ok = file:del_dir_r(proplists:get_value(dir, Config)).

commits(Config) ->
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	Body = get(Config, "/"),
	assert_theme(Body),
	{_, _} = binary:match(Body, <<"href=\"", (loc(<<"/branch">>))/binary, "\"">>),
	{_, _} = binary:match(Body, <<"href=\"", (loc(<<"/commit/", Sha/binary>>))/binary, "\"><code>">>),
	{_, _} = binary:match(Body, <<"href=\"", (loc(<<"/commit/", Sha/binary>>))/binary, "\">Add g</a>">>),
	{_, _} = binary:match(Body, <<"<code>repo</code> <code>review</code>">>),
	{_, _} = binary:match(Body, <<"1 commit">>),
	{_, _} = binary:match(Body, <<"11 files <span class=\"add\">+22</span> <span class=\"del\">-3</span>">>),
	nomatch = binary:match(Body, <<">Prev<">>),
	nomatch = binary:match(Body, <<">Next<">>),
	nomatch = binary:match(Body, <<">Back<">>),
	nomatch = binary:match(Body, <<"Base">>),
	nomatch = binary:match(Body, <<"Root">>).

%% An unchanged branch has no commits. A later commit that only adds
%% lines and one that only removes them stay distinct, even when the
%% branch as a whole is back where it started.
index_stats(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	try
		index_stats_lines(Config, Dir)
	after
		restore_env(repos, Repo0)
	end.

index_stats_lines(Config, Dir) ->
	Repo = filename:join(Dir, "stats"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "n.txt"), <<"a\n">>),
	git(Repo, ["add", "n.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	ok = application:set_env(reverend, repos, [{stats, Repo}]),
	Empty = get(Config, "/"),
	{_, _} = binary:match(Empty, <<"<code>stats</code> <code>master</code>">>),
	{_, _} = binary:match(Empty, <<"0 commits">>),
	{_, _} = binary:match(Empty, <<"0 files <span class=\"add\">+0</span> <span class=\"del\">-0</span>">>),
	{_, _} = binary:match(Empty, <<"No commits on this branch.">>),
	nomatch = binary:match(Empty, <<">Prev<">>),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "n.txt"), <<"a\nb\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Add line"]),
	ok = file:write_file(filename:join(Repo, "n.txt"), <<"a\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Drop line"]),
	Body = get(Config, "/"),
	{_, _} = binary:match(Body, <<"<code>stats</code> <code>review</code>">>),
	{_, _} = binary:match(Body, <<"2 commits">>),
	{_, _} = binary:match(Body, <<"0 files <span class=\"add\">+0</span> <span class=\"del\">-0</span>">>),
	{Start, _} = binary:match(Body, <<"1 file <span class=\"add\">+1</span> <span class=\"del\">-0</span>">>),
	<<_:Start/binary, After/binary>> = Body,
	{_, _} = binary:match(After, <<"1 file <span class=\"add\">+0</span> <span class=\"del\">-1</span>">>),
	{_, _} = binary:match(Body, <<"Add line">>),
	{Add, _} = binary:match(Body, <<"Add line">>),
	<<_:Add/binary, AfterAdd/binary>> = Body,
	{_, _} = binary:match(AfterAdd, <<"Drop line">>).

%% Two checkouts share a commit. A line comment stays on the checkout
%% it was written on. A path that is not a repository is listed with
%% the others.
repos(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repos0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		repos_lines(Config, Dir)
	after
		restore_env(repos, Repos0),
		restore_env(comments_file, Comments0)
	end.

repos_lines(Config, Dir) ->
	Left = filename:join(Dir, "left"),
	ok = file:make_dir(Left),
	git(Left, ["init", "-b", "master"]),
	git(Left, ["config", "user.email", "test@example.com"]),
	git(Left, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Left, "same.txt"), <<"keep\n">>),
	git(Left, ["add", "same.txt"]),
	git(Left, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Left),
	git(Dir, ["clone", "--local", Left, "right"]),
	Right = filename:join(Dir, "right"),
	git(Right, ["config", "user.email", "test@example.com"]),
	git(Right, ["config", "user.name", "reverend"]),
	git(Left, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Left, "same.txt"), <<"keep\nleft\n">>),
	git(Left, ["commit", "--no-gpg-sign", "-am", "Left only"]),
	LeftTip = rev(Left),
	git(Right, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Right, "same.txt"), <<"keep\nright\n">>),
	git(Right, ["commit", "--no-gpg-sign", "-am", "Right only"]),
	Broken = filename:join(Dir, "nope"),
	ok = file:make_dir(Broken),
	Comments = filename:join(Dir, "repos-comments"),
	ok = file:write_file(Comments, [
		<<"%% coding: latin-1\n">>,
		io_lib:format("~p.~n", [{Base, <<"same.txt">>, 1, <<"legacy">>}])
	]),
	ok = application:set_env(reverend, repos, [
		{left, Left},
		{nope, Broken},
		{right, Right}
	]),
	ok = application:set_env(reverend, comments_file, Comments),
	Home = get(Config, "/"),
	{LeftAt, _} = binary:match(Home, <<"Left only">>),
	{NopeAt, _} = binary:match(Home, <<"<code>nope</code>">>),
	{RightAt, _} = binary:match(Home, <<"Right only">>),
	true = LeftAt < NopeAt,
	true = NopeAt < RightAt,
	nomatch = binary:match(Home, <<">Prev<">>),
	LeftIndex = get(Config, "/left"),
	{_, _} = binary:match(LeftIndex, <<"Left only">>),
	nomatch = binary:match(LeftIndex, <<"Right only">>),
	{ok, {{_, 404, _}, _, _}} = request(get, Config, "/missing"),
	{ok, {{_, 404, _}, _, _}} = request(get, Config, "/left/commit/zzzz"),
	{ok, {{_, 404, _}, _, _}} = request(get, Config,
		"/right/commit/" ++ binary_to_list(LeftTip)),
	BasePage = "/left/commit/" ++ binary_to_list(Base),
	LeftPage = get(Config, BasePage),
	nomatch = binary:match(LeftPage, <<"<p>legacy</p>">>),
	nomatch = binary:match(get(Config, "/right/commit/" ++ binary_to_list(Base)),
		<<"<p>legacy</p>">>),
	Token = token(LeftPage),
	{ok, {{_, 400, _}, _, _}} = post(Config, [
		{<<"token">>, Token},
		{<<"project">>, <<"missing">>},
		{<<"commit">>, Base},
		{<<"path">>, <<"same.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"nope">>},
		{<<"return">>, <<"/left/commit/", Base/binary>>}
	]),
	{ok, {{_, 303, _}, Headers, _}} = post(Config, [
		{<<"token">>, Token},
		{<<"project">>, <<"left">>},
		{<<"commit">>, Base},
		{<<"path">>, <<"same.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"only left">>},
		{<<"return">>, <<"/branch">>}
	]),
	{_, "/#comment-1"} = lists:keyfind("location", 1, Headers),
	{ok, [_, Stored]} = file:consult(Comments),
	Stored = {<<"left">>, Base, <<"same.txt">>, 1, <<"only left">>},
	{ok, {{_, 303, _}, RightHeaders, _}} = post(Config, [
		{<<"token">>, Token},
		{<<"project">>, <<"right">>},
		{<<"commit">>, Base},
		{<<"path">>, <<"same.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"only right">>},
		{<<"return">>, <<"/right/commit/", Base/binary>>}
	]),
	{_, RightLocation} = lists:keyfind("location", 1, RightHeaders),
	RightLocation = "/right/commit/" ++ binary_to_list(Base) ++ "#comment-2",
	LeftShown = get(Config, BasePage),
	RightShown = get(Config, "/right/commit/" ++ binary_to_list(Base)),
	{_, _} = binary:match(LeftShown, <<"id=\"comment-1\"">>),
	{_, _} = binary:match(LeftShown, <<"<p>only left</p>">>),
	nomatch = binary:match(LeftShown, <<"only right">>),
	{_, _} = binary:match(RightShown, <<"id=\"comment-2\"">>),
	{_, _} = binary:match(RightShown, <<"<p>only right</p>">>),
	nomatch = binary:match(RightShown, <<"only left">>),
	{_, _} = binary:match(get(Config, "/left/branch"), <<">Prev<">>).

commit_diff(Config) ->
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	Body = get(Config, loc("/commit/" ++ binary_to_list(Sha))),
	assert_diff(Body),
	assert_private_cache(),
	{_, _} = binary:match(Body,
		<<"href=\"", (loc(<<"/commit/", Sha/binary>>))/binary, "\" class=\"here\"">>).

branch_diff(Config) ->
	Body = get(Config, loc("/branch")),
	assert_diff(Body),
	{_, _} = binary:match(Body, <<"href=\"", (loc(<<"/branch">>))/binary, "\" class=\"here\"">>).

comment(Config) ->
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	{comments, Comments} = lists:keyfind(comments, 1, Config),
	Token = page_token(Config, Sha),
	{ok, {{_, 400, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, <<"why g">>},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	false = filelib:is_file(Comments),
	{ok, {{_, 400, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, <<>>},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	false = filelib:is_file(Comments),
	{ok, {{_, 303, _}, Headers, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, <<"why g">>},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	{_, Location} = lists:keyfind("location", 1, Headers),
	Expected = loc("/commit/" ++ binary_to_list(Sha)) ++ "#comment-1",
	Expected = Location,
	{ok, [First]} = file:consult(Comments),
	First = {<<"repo">>, Sha, <<"src/t.erl">>, 6, <<"why g">>},
	Cafe = unicode:characters_to_binary("src/caf" ++ [233] ++ ".erl"),
	Text = <<Cafe/binary, 255>>,
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, Cafe},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, Text},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	{ok, [First, {<<"repo">>, Sha, Cafe, 1, Text}]} = file:consult(Comments),
	{ok, Stored} = file:read_file(Comments),
	[_] = binary:matches(Stored, <<"%% coding: latin-1">>),
	Markup = <<"line1\n<tag>">>,
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, Markup},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	Shown = get(Config, loc("/commit/" ++ binary_to_list(Sha))),
	Branch = get(Config, loc("/branch")),
	{_, _} = binary:match(Shown, <<"<p>why g</p>">>),
	{_, _} = binary:match(Shown, <<"<p>line1\n&lt;tag&gt;</p>">>),
	{_, _} = binary:match(Branch, <<"<p>why g</p>">>),
	{_, _} = binary:match(Branch, <<"<p>line1\n&lt;tag&gt;</p>">>),
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo = filename:join(Dir, "repo"),
	Parent = string:trim(git(Repo, ["rev-parse", binary_to_list(Sha) ++ "^"])),
	Old = <<"name=\"commit\" value=\"", Parent/binary,
		"\"/><input type=\"hidden\" name=\"path\" value=\"src/old.erl\"">>,
	{_, _} = binary:match(Shown, Old),
	{_, _} = binary:match(Branch, Old),
	{ok, {{_, 303, _}, BranchHeaders, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Parent},
		{<<"path">>, <<"src/old.erl">>},
		{<<"side">>, <<"old">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"from branch">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	{_, BranchLocation} = lists:keyfind("location", 1, BranchHeaders),
	BranchLocation = loc("/branch") ++ "#comment-4",
	{_, _} = binary:match(get(Config, loc("/commit/" ++ binary_to_list(Sha))),
		<<"<p>from branch</p>">>),
	{_, _} = binary:match(get(Config, loc("/branch")), <<"<p>from branch</p>">>).

%% Each comment names the revision it was written on. Two comments
%% on the same line share one box.
comment_box(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		comment_box_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

comment_box_lines(Config, Dir) ->
	Repo = filename:join(Dir, "box"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "n.txt"), <<"keep\n">>),
	git(Repo, ["add", "n.txt"]),
	git(Repo, ["commit", "--no-gpg-sign",
		"--date=2020-01-02T03:04:05+00:00", "-m", "Add"]),
	Add = rev(Repo),
	ok = file:write_file(filename:join(Repo, "n.txt"), <<"keep\nmore\n">>),
	git(Repo, ["commit", "--no-gpg-sign",
		"--date=2020-06-07T08:09:10+00:00", "-am", "Edit"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{box, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "box-comments")),
	Token = page_token(Config, Edit),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"n.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"from add">>},
		{<<"return">>, loc(<<"/commit/", Edit/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Edit},
		{<<"path">>, <<"n.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"from edit">>},
		{<<"return">>, loc(<<"/commit/", Edit/binary>>)}
	]),
	Body = page(Config, Edit),
	AddShort = binary:part(Add, 0, 7),
	EditShort = binary:part(Edit, 0, 7),
	{_, _} = binary:match(Body, iolist_to_binary([
		<<"<div class=\"note\" id=\"comment-1\"><p class=\"meta\"><a href=\"#comment-1\">#comment-1</a> 2 Jan 2020, 03:04 <a href=\"">>,
		loc(<<"/commit/", Add/binary>>), <<"#comment-1\">">>, AddShort,
		<<"</a> <button type=\"button\" class=\"edit\">Edit</button>">>,
		<<" <button type=\"submit\" form=\"ops-1\" name=\"delete\" value=\"1\">Delete</button></p><p>from add</p>">>
	])),
	{_, _} = binary:match(Body, iolist_to_binary([
		<<"<div class=\"note\" id=\"comment-2\"><p class=\"meta\"><a href=\"#comment-2\">#comment-2</a> 7 Jun 2020, 08:09 <a href=\"">>,
		loc(<<"/commit/", Edit/binary>>), <<"#comment-2\">">>, EditShort,
		<<"</a> <button type=\"button\" class=\"edit\">Edit</button>">>,
		<<" <button type=\"submit\" form=\"ops-2\" name=\"delete\" value=\"1\">Delete</button></p><p>from edit</p>">>
	])),
	{_, _} = binary:match(Body, <<"<textarea name=\"text\" rows=\"4\">\nfrom add</textarea>">>),
	{_, _} = binary:match(Body, <<"<textarea name=\"text\" rows=\"4\">\nfrom edit</textarea>">>),
	{_, _} = binary:match(Body, <<"</div><form class=\"comment\" method=\"post\" action=\"/comments\">">>).

%% Editing and deleting keep the comment's number. An older tuple
%% keeps its shape. A deleted note stays on the line as [deleted].
revise(Config) ->
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Comments0 = application:get_env(reverend, comments_file),
	Comments = filename:join(Dir, "revise"),
	ok = application:set_env(reverend, comments_file, Comments),
	try
		Token = page_token(Config, Sha),
		Return = loc(<<"/commit/", Sha/binary>>),
		Page = loc("/commit/" ++ binary_to_list(Sha)),
		{ok, {{_, 400, _}, _, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"1">>},
			{<<"text">>, <<"x">>},
			{<<"return">>, Return}
		]),
		{ok, {{_, 400, _}, _, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"0">>},
			{<<"text">>, <<"x">>},
			{<<"return">>, Return}
		]),
		{ok, {{_, 400, _}, _, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"1">>},
			{<<"text">>, <<>>},
			{<<"return">>, Return}
		]),
		{ok, {{_, 400, _}, _, _}} = post(Config, [
			{<<"token">>, <<"nope">>},
			{<<"comment">>, <<"1">>},
			{<<"delete">>, <<"1">>},
			{<<"return">>, Return}
		]),
		false = filelib:is_file(Comments),
		%% The comments path itself may be a symlink. Do not read it
		%% or write through it, and do not create a dangling target.
		Decoy = filename:join(Dir, "decoy"),
		ok = file:write_file(Decoy, <<"secret">>),
		Link = filename:join(Dir, "revise-link"),
		ok = file:make_symlink(Decoy, Link),
		ok = application:set_env(reverend, comments_file, Link),
		{ok, {{_, LinkStatus, _}, _, _}} = post(Config, [
			{<<"project">>, name()},
			{<<"token">>, Token},
			{<<"commit">>, Sha},
			{<<"path">>, <<"src/t.erl">>},
			{<<"side">>, <<"new">>},
			{<<"line">>, <<"6">>},
			{<<"text">>, <<"via link">>},
			{<<"return">>, Return}
		]),
		true = LinkStatus =/= 303,
		{ok, <<"secret">>} = file:read_file(Decoy),
		Leak = filename:join(Dir, "leak"),
		ok = file:write_file(Leak, [
			<<"%% coding: latin-1\n">>,
			io_lib:format("~p.~n", [{Sha, <<"src/t.erl">>, 6, <<"leaked">>}])
		]),
		LeakLink = filename:join(Dir, "leak-link"),
		ok = file:make_symlink(Leak, LeakLink),
		ok = application:set_env(reverend, comments_file, LeakLink),
		{ok, {{_, _, _}, _, LeakBody}} = request(get, Config, Page),
		nomatch = binary:match(LeakBody, <<"leaked">>),
		Dangle = filename:join(Dir, "dangle"),
		DangleTarget = filename:join(Dir, "dangle-target"),
		ok = file:make_symlink(DangleTarget, Dangle),
		ok = application:set_env(reverend, comments_file, Dangle),
		{ok, {{_, DangleStatus, _}, _, _}} = post(Config, [
			{<<"project">>, name()},
			{<<"token">>, Token},
			{<<"commit">>, Sha},
			{<<"path">>, <<"src/t.erl">>},
			{<<"side">>, <<"new">>},
			{<<"line">>, <<"6">>},
			{<<"text">>, <<"via dangle">>},
			{<<"return">>, Return}
		]),
		true = DangleStatus =/= 303,
		false = filelib:is_file(DangleTarget),
		%% An empty regular file still needs the latin-1 header.
		%% ~p writes byte 233 raw, and consult rejects that as UTF-8.
		Empty = filename:join(Dir, "empty"),
		ok = file:write_file(Empty, <<>>),
		ok = application:set_env(reverend, comments_file, Empty),
		{ok, {{_, 303, _}, _, _}} = post(Config, [
			{<<"project">>, name()},
			{<<"token">>, Token},
			{<<"commit">>, Sha},
			{<<"path">>, <<"src/caf", 233, ".erl">>},
			{<<"side">>, <<"new">>},
			{<<"line">>, <<"1">>},
			{<<"text">>, <<"hello", 233>>},
			{<<"return">>, Return}
		]),
		{ok, [{_, Sha, <<"src/caf", 233, ".erl">>, 1, <<"hello", 233>>}]} =
			file:consult(Empty),
		ok = application:set_env(reverend, comments_file, Comments),
		ok = file:write_file(Comments, [
			<<"%% coding: latin-1\n">>,
			io_lib:format("~p.~n", [{Sha, <<"src/t.erl">>, 6, <<"old">>}])
		]),
		ok = file:make_symlink(Decoy, Comments ++ ".tmp"),
		{ok, {{_, 303, _}, Headers, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"1">>},
			{<<"text">>, <<"newer">>},
			{<<"return">>, Return}
		]),
		{_, Location} = lists:keyfind("location", 1, Headers),
		Location = Page ++ "#comment-1",
		{ok, [{Sha, <<"src/t.erl">>, 6, <<"newer">>}]} = file:consult(Comments),
		{ok, <<"secret">>} = file:read_file(Decoy),
		{ok, #file_info{mode = Mode}} = file:read_file_info(Comments),
		0 = Mode band 8#077,
		{ok, {{_, 200, _}, PageHeaders, Shown}} = request(get, Config, Page),
		{_, "frame-ancestors 'none'"} = lists:keyfind(
			"content-security-policy", 1, PageHeaders),
		{_, _} = binary:match(Shown, <<"<p>newer</p>">>),
		{_, _} = binary:match(Shown,
			<<"<textarea name=\"text\" rows=\"4\">\nnewer</textarea>">>),
		{_, _} = binary:match(Shown,
			<<"<button type=\"button\" class=\"edit\">Edit</button>">>),
		{_, _} = binary:match(Shown, <<"name=\"delete\" value=\"1\"">>),
		nomatch = binary:match(Shown, <<"<p>old</p>">>),
		ok = file:change_mode(Comments, 8#644),
		{ok, {{_, 303, _}, SecondHeaders, _}} = post(Config, [
			{<<"project">>, name()},
			{<<"token">>, Token},
			{<<"commit">>, Sha},
			{<<"path">>, <<"src/t.erl">>},
			{<<"side">>, <<"new">>},
			{<<"line">>, <<"6">>},
			{<<"text">>, <<"second">>},
			{<<"return">>, Return}
		]),
		{_, SecondLocation} = lists:keyfind("location", 1, SecondHeaders),
		SecondLocation = Page ++ "#comment-2",
		{ok, #file_info{mode = AppendMode}} = file:read_file_info(Comments),
		0 = AppendMode band 8#077,
		{ok, Before} = file:read_file(Comments),
		{ok, {{_, 400, _}, _, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"9">>},
			{<<"text">>, <<"nope">>},
			{<<"return">>, Return}
		]),
		{ok, Before} = file:read_file(Comments),
		{ok, {{_, 303, _}, DeleteHeaders, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"1">>},
			{<<"delete">>, <<"1">>},
			{<<"return">>, Return}
		]),
		{_, DeleteLocation} = lists:keyfind("location", 1, DeleteHeaders),
		DeleteLocation = Page ++ "#comment-1",
		{ok, [
			{Sha, <<"src/t.erl">>, 6, deleted},
			{<<"repo">>, Sha, <<"src/t.erl">>, 6, <<"second">>}
		]} = file:consult(Comments),
		Deleted = get(Config, Page),
		{_, _} = binary:match(Deleted, <<"id=\"comment-1\"">>),
		{_, _} = binary:match(Deleted, <<"<p>[deleted]</p>">>),
		{_, _} = binary:match(Deleted, <<"id=\"comment-2\"">>),
		{_, _} = binary:match(Deleted, <<"<p>second</p>">>),
		nomatch = binary:match(Deleted, <<"<p>newer</p>">>),
		{ok, {{_, 303, _}, _, _}} = post(Config, [
			{<<"token">>, Token},
			{<<"comment">>, <<"1">>},
			{<<"text">>, <<"\nkept">>},
			{<<"return">>, Return}
		]),
		{ok, [
			{Sha, <<"src/t.erl">>, 6, <<"\nkept">>},
			{<<"repo">>, Sha, <<"src/t.erl">>, 6, <<"second">>}
		]} = file:consult(Comments),
		Restored = get(Config, Page),
		{_, _} = binary:match(Restored, <<"<p>\nkept</p>">>),
		{_, _} = binary:match(Restored,
			<<"<textarea name=\"text\" rows=\"4\">\n\nkept</textarea>">>),
		{_, _} = binary:match(Restored, <<"id=\"comment-2\"">>),
		nomatch = binary:match(Restored, <<"<p>[deleted]</p>">>)
	after
		restore_env(comments_file, Comments0)
	end.

%% A comment stays on the line after later commits shift or edit it,
%% on those commit pages and on All changes. A comment made on All
%% changes follows the line back.
follow(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_lines(Config, Dir) ->
	Repo = filename:join(Dir, "follow"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	git(Repo, ["checkout", "-b", "review"]),
	Track = filename:join(Repo, "track.txt"),
	ok = file:write_file(Track,
		<<"l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nmark-line\nl11\nl12\n">>),
	git(Repo, ["add", "track.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add mark"]),
	Add = rev(Repo),
	ok = file:write_file(Track,
		<<"top\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nmark-line\nl11\nl12\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Change top"]),
	Top = rev(Repo),
	ok = file:write_file(Track, <<
		"top\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\n",
		"ins\nmark-line\nl11\nl12\n"
	>>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Shift mark"]),
	Shift = rev(Repo),
	ok = file:write_file(Track, <<
		"top\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\n",
		"ins\nmarked-line\nl11\nl12\n"
	>>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit mark"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{follow, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "follow-comments")),
	Token = page_token(Config, Add),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"track.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"10">>},
		{<<"text">>, <<"on mark">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	%% This commit does not show the line, so the comment has nowhere to sit.
	nomatch = binary:match(page(Config, Top), <<"<p>on mark</p>">>),
	ShiftBody = page(Config, Shift),
	assert_note(ShiftBody, <<"mark-line">>, <<"on mark">>),
	refute_note(ShiftBody, <<"ins">>, <<"on mark">>),
	EditBody = page(Config, Edit),
	assert_note(EditBody, <<"marked-line">>, <<"on mark">>),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"marked-line">>, <<"on mark">>),
	refute_note(Branch, <<"ins">>, <<"on mark">>),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Edit},
		{<<"path">>, <<"track.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"11">>},
		{<<"text">>, <<"from all">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	assert_note(page(Config, Add), <<"mark-line">>, <<"from all">>),
	assert_note(page(Config, Shift), <<"mark-line">>, <<"from all">>),
	assert_note(get(Config, loc("/branch")), <<"marked-line">>, <<"from all">>),
	nomatch = binary:match(page(Config, Top), <<"<p>from all</p>">>).

%% A comment follows the line across a rename, in both directions.
follow_rename(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_rename_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_rename_lines(Config, Dir) ->
	Repo = filename:join(Dir, "rename"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "old.txt"),
		<<"keep1\nkeep2\ndrop this\nkeep4\n">>),
	git(Repo, ["add", "old.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add old"]),
	Add = rev(Repo),
	git(Repo, ["mv", "old.txt", "new.txt"]),
	ok = file:write_file(filename:join(Repo, "new.txt"),
		<<"keep1\nkeep2\nkeep4\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Rename"]),
	Rename = rev(Repo),
	ok = application:set_env(reverend, repos, [{rename, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "rename-comments")),
	Token = page_token(Config, Add),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"old.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on keep1">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	RenameBody = page(Config, Rename),
	assert_note(RenameBody, <<"keep1">>, <<"on keep1">>),
	refute_note(RenameBody, <<"keep2">>, <<"on keep1">>),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"keep1">>, <<"on keep1">>),
	refute_note(Branch, <<"keep2">>, <<"on keep1">>),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Rename},
		{<<"path">>, <<"new.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"from new">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	assert_note(page(Config, Add), <<"keep1">>, <<"from new">>),
	assert_note(get(Config, loc("/branch")), <<"keep1">>, <<"from new">>).

%% An insert and an edit in one hunk must not stick the comment
%% to the inserted line. A removed neighbour must not take it either.
follow_hunk(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_hunk_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_hunk_lines(Config, Dir) ->
	Repo = filename:join(Dir, "hunk"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"a\nkeep-f\nc\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"), <<"drop\nkeep-g\nc\n">>),
	git(Repo, ["add", "f.txt", "g.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add"]),
	Add = rev(Repo),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"a\nINSERTED\nkeep-f-edited\nc\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"), <<"keep-g-edited\nc\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{hunk, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "hunk-comments")),
	Token = page_token(Config, Add),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"on keep">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"g.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on drop">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"g.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"on gkeep">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	Body = page(Config, Edit),
	assert_note(Body, <<"keep-f-edited">>, <<"on keep">>),
	refute_note(Body, <<"INSERTED">>, <<"on keep">>),
	assert_note(Body, <<"keep-g-edited">>, <<"on gkeep">>),
	refute_note(Body, <<"keep-g-edited">>, <<"on drop">>),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"keep-f-edited">>, <<"on keep">>),
	refute_note(Branch, <<"INSERTED">>, <<"on keep">>).

%% The merge folds the side branch into one hunk. The comment still
%% follows keep through the commits that edited it.
follow_merge(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_merge_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_merge_lines(Config, Dir) ->
	Repo = filename:join(Dir, "merge"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"a\nkeep\nc\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"a\nkeep-edited\nc\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"a\nINSERTED\nkeep-edited\nc\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	git(Repo, ["checkout", "-b", "review", "master"]),
	git(Repo, ["merge", "--no-ff", "--no-gpg-sign", "-m", "Merge", "side"]),
	ok = application:set_env(reverend, repos, [{merge, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "merge-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"on keep">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"keep-edited">>, <<"on keep">>),
	refute_note(Branch, <<"INSERTED">>, <<"on keep">>).

%% One commit inserts a longer name and rewrites the commented line.
%% The note follows the rewrite. A shared dot is not a match.
follow_prefix(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_prefix_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_prefix_lines(Config, Dir) ->
	Repo = filename:join(Dir, "prefix"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"function_name\n">>),
	ok = file:write_file(filename:join(Repo, "h.txt"), <<"function_name\n">>),
	ok = file:write_file(filename:join(Repo, "dot.txt"), <<"done.\n">>),
	git(Repo, ["add", "f.txt", "h.txt", "dot.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add"]),
	Add = rev(Repo),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_helper\nfunc\n">>),
	ok = file:write_file(filename:join(Repo, "h.txt"),
		<<"helper_function_name\nfunc2\n">>),
	ok = file:write_file(filename:join(Repo, "dot.txt"), <<"other.\nextra\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{prefix, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "prefix-comments")),
	Token = page_token(Config, Add),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on fn">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"h.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on h">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"dot.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on dot">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	Body = page(Config, Edit),
	assert_note(Body, <<"func">>, <<"on fn">>),
	refute_note(Body, <<"function_name_helper">>, <<"on fn">>),
	assert_note(Body, <<"func2">>, <<"on h">>),
	refute_note(Body, <<"helper_function_name">>, <<"on h">>),
	refute_note(Body, <<"other.">>, <<"on dot">>),
	refute_note(Body, <<"extra">>, <<"on dot">>),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"func">>, <<"on fn">>),
	refute_note(Branch, <<"function_name_helper">>, <<"on fn">>),
	assert_note(Branch, <<"func2">>, <<"on h">>),
	refute_note(Branch, <<"helper_function_name">>, <<"on h">>),
	refute_note(Branch, <<"other.">>, <<"on dot">>).

%% Insert and rewrite live on a side branch. A note from before either
%% change follows the rewrite on the merge, not the inserted line.
follow_side(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_side_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_side_lines(Config, Dir) ->
	Repo = filename:join(Dir, "side"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"function_name\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"), <<"target-line\n">>),
	git(Repo, ["add", "f.txt", "g.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "marker"), <<"m\n">>),
	git(Repo, ["add", "marker"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Side"]),
	Side = rev(Repo),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_helper\nfunction_name\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"),
		<<"target-line-extra\ntarget-line\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_helper\nfunc\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"),
		<<"target-line-extra\nzz\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Edit = rev(Repo),
	git(Repo, ["checkout", "-b", "review", "master"]),
	git(Repo, ["merge", "--no-ff", "--no-gpg-sign", "-m", "Merge", "side"]),
	ok = application:set_env(reverend, repos, [{side, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "side-comments")),
	Token = page_token(Config, Side),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Side},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on fn">>},
		{<<"return">>, loc(<<"/commit/", Side/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Side},
		{<<"path">>, <<"g.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"from side">>},
		{<<"return">>, loc(<<"/commit/", Side/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"g.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"from base">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Body = page(Config, Edit),
	assert_note(Body, <<"func">>, <<"on fn">>),
	refute_note(Body, <<"function_name_helper">>, <<"on fn">>),
	assert_note(Body, <<"zz">>, <<"from side">>),
	assert_note(Body, <<"zz">>, <<"from base">>),
	refute_note(Body, <<"target-line-extra">>, <<"from side">>),
	refute_note(Body, <<"target-line-extra">>, <<"from base">>),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"func">>, <<"on fn">>),
	refute_note(Branch, <<"function_name_helper">>, <<"on fn">>),
	assert_note(Branch, <<"zz">>, <<"from side">>),
	assert_note(Branch, <<"zz">>, <<"from base">>),
	refute_note(Branch, <<"target-line-extra">>, <<"from side">>),
	refute_note(Branch, <<"target-line-extra">>, <<"from base">>).

%% Main has a newer commit that does not touch the line, and another
%% file deleted on main and edited on the side. The merge keeps the
%% side text. The note follows that text, not the inserted neighbour
%% and not the deletion.
follow_main(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_main_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_main_lines(Config, Dir) ->
	Repo = filename:join(Dir, "main"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"count\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"), <<"keep\n">>),
	git(Repo, ["add", "f.txt", "g.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"n\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Rewrite"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"counter\nn\n">>),
	ok = file:write_file(filename:join(Repo, "g.txt"), <<"keep-edited\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	Side = rev(Repo),
	git(Repo, ["checkout", "master"]),
	ok = file:write_file(filename:join(Repo, "other.txt"), <<"other\n">>),
	git(Repo, ["add", "other.txt"]),
	git(Repo, ["rm", "g.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Noise"]),
	Main = rev(Repo),
	git(Repo, ["checkout", "-b", "review"]),
	git(Repo, ["checkout", "side", "--", "f.txt", "g.txt"]),
	Tree = rev_out(git(Repo, ["write-tree"])),
	Merge = rev_out(git(Repo, ["commit-tree", Tree,
		"-p", Main, "-p", Side, "-m", "Merge"])),
	git(Repo, ["reset", "--hard", Merge]),
	ok = application:set_env(reverend, repos, [{main, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "main-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on count">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"g.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on keep">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"n">>, <<"on count">>),
	refute_note(Branch, <<"counter">>, <<"on count">>),
	assert_note(Branch, <<"keep-edited">>, <<"on keep">>).

%% Both parents of the merge touch the file, so the merge commit is
%% the last touch. The note still follows the side that rewrote the
%% line, in both directions.
follow_join(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_join_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_join_lines(Config, Dir) ->
	Repo = filename:join(Dir, "join"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"count\nkeep\ntail\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"n\nkeep\ntail\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Rewrite"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"counter\nn\nkeep\ntail\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	git(Repo, ["checkout", "master"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"count\nkeep\ntail-main\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Main"]),
	git(Repo, ["checkout", "-b", "review"]),
	git(Repo, ["merge", "--no-ff", "--no-gpg-sign", "-m", "Merge", "side"]),
	Merge = rev(Repo),
	ok = application:set_env(reverend, repos, [{join, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "join-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on count">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"n">>, <<"on count">>),
	refute_note(Branch, <<"counter">>, <<"on count">>),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Merge},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"from merge">>},
		{<<"return">>, loc(<<"/commit/", Merge/binary>>)}
	]),
	assert_note(page(Config, Base), <<"count">>, <<"from merge">>),
	refute_note(page(Config, Base), <<"keep">>, <<"from merge">>).

%% A diff line may hold a byte that is not UTF-8. Scoring that hunk
%% must not crash the page, and the note stays off the inserted line.
follow_byte(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_byte_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_byte_lines(Config, Dir) ->
	Repo = filename:join(Dir, "byte"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "root"), <<"root\n">>),
	git(Repo, ["add", "root"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Root"]),
	git(Repo, ["checkout", "-b", "review"]),
	E = <<233>>,
	ok = file:write_file(filename:join(Repo, "b.txt"),
		<<"keep\n\t", E/binary, "\n">>),
	git(Repo, ["add", "b.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add"]),
	Add = rev(Repo),
	ok = file:write_file(filename:join(Repo, "b.txt"),
		<<"keep\n\tINSERTED\n\t", E/binary, "x\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{byte, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "byte-comments")),
	Token = page_token(Config, Add),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Add},
		{<<"path">>, <<"b.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"on e">>},
		{<<"return">>, loc(<<"/commit/", Add/binary>>)}
	]),
	Body = page(Config, Edit),
	assert_note(Body, <<$\t, E/binary, "x">>, <<"on e">>),
	refute_note(Body, <<$\t, "INSERTED">>, <<"on e">>).

%% The commits diverged. A diff of the two tips pairs the longer
%% name. The note follows the rewritten line through the fork.
follow_fork(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_fork_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_fork_lines(Config, Dir) ->
	Repo = filename:join(Dir, "fork"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"function_name\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_helper\nfunction_name\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_helper\nfunc\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Side = rev(Repo),
	git(Repo, ["checkout", "master"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"function_name_changed\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Main"]),
	Main = rev(Repo),
	ok = application:set_env(reverend, repos, [{fork, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "fork-comments")),
	Token = page_token(Config, Side),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Side},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on helper">>},
		{<<"return">>, loc(<<"/commit/", Side/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Side},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"2">>},
		{<<"text">>, <<"on func">>},
		{<<"return">>, loc(<<"/commit/", Side/binary>>)}
	]),
	Body = page(Config, Main),
	assert_note(Body, <<"function_name_changed">>, <<"on func">>),
	refute_note(Body, <<"function_name_changed">>, <<"on helper">>).

%% A star in the path must not follow a different file. That file's
%% commits would win the branch, and the note would sit on the insert.
follow_glob(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_glob_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_glob_lines(Config, Dir) ->
	Repo = filename:join(Dir, "glob"),
	Path = <<"a*b.txt">>,
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, Path), <<"count\n">>),
	git(Repo, ["add", "--", ":(literal)a*b.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, Path), <<"n\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Rewrite"]),
	ok = file:write_file(filename:join(Repo, Path), <<"counter\nn\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	Side = rev(Repo),
	git(Repo, ["checkout", "master"]),
	ok = file:write_file(filename:join(Repo, "aXXXb.txt"), <<"noise1\n">>),
	git(Repo, ["add", "aXXXb.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Noise1"]),
	ok = file:write_file(filename:join(Repo, "aXXXb.txt"), <<"noise2\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Noise2"]),
	ok = file:write_file(filename:join(Repo, "aXXXb.txt"), <<"noise3\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Noise3"]),
	Main = rev(Repo),
	git(Repo, ["checkout", "-b", "review"]),
	git(Repo, ["checkout", "side", "--", ":(literal)a*b.txt"]),
	Tree = rev_out(git(Repo, ["write-tree"])),
	Merge = rev_out(git(Repo, ["commit-tree", Tree,
		"-p", Main, "-p", Side, "-m", "Merge"])),
	git(Repo, ["reset", "--hard", Merge]),
	ok = application:set_env(reverend, repos, [{glob, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "glob-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, Path},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on count">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"n">>, <<"on count">>),
	refute_note(Branch, <<"counter">>, <<"on count">>).

%% Notes stored as {Revision, Path, Side, Line, Text} still show.
%% The old side names the child commit. The line is in the parent.
follow_stored(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_stored_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_stored_lines(Config, Dir) ->
	Repo = filename:join(Dir, "stored"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"keep\ndrop\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Add"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"keep\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Drop"]),
	Child = rev(Repo),
	Comments = filename:join(Dir, "stored-comments"),
	ok = file:write_file(Comments, [
		<<"%% coding: latin-1\n">>,
		io_lib:format("~p.~n", [{Child, <<"f.txt">>, new, 1, <<"on keep">>}]),
		io_lib:format("~p.~n", [{Child, <<"f.txt">>, old, 2, <<"on drop">>}])
	]),
	ok = application:set_env(reverend, repos, [{stored, Repo}]),
	ok = application:set_env(reverend, comments_file, Comments),
	Body = page(Config, Child),
	assert_note(Body, <<"keep">>, <<"on keep">>),
	assert_note(Body, <<"drop">>, <<"on drop">>).

%% A branch comment stored the range Base..Head. The old line is in
%% Base and the new line is in Head. The old line must not keep that
%% number once the file changes.
follow_range(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_range_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_range_lines(Config, Dir) ->
	Repo = filename:join(Dir, "range"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"drop\nkeep\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"keep\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Head"]),
	Head = rev(Repo),
	Range = <<Base/binary, "..", Head/binary>>,
	Comments = filename:join(Dir, "range-comments"),
	ok = file:write_file(Comments, [
		<<"%% coding: latin-1\n">>,
		io_lib:format("~p.~n", [{Range, <<"f.txt">>, old, 1, <<"on drop">>}]),
		io_lib:format("~p.~n", [{Range, <<"f.txt">>, new, 1, <<"on keep">>}])
	]),
	ok = application:set_env(reverend, repos, [{range, Repo}]),
	ok = application:set_env(reverend, comments_file, Comments),
	Body = get(Config, loc("/branch")),
	assert_note(Body, <<"drop">>, <<"on drop">>),
	refute_note(Body, <<"keep">>, <<"on drop">>),
	assert_note(Body, <<"keep">>, <<"on keep">>).

%% The other parent edits this file more often, on other lines.
%% The note stays on the rewritten line, not on the insert above it.
follow_often(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_often_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_often_lines(Config, Dir) ->
	Repo = filename:join(Dir, "often"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"count\ntail\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"n\ntail\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Rewrite"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"counter\nn\ntail\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Insert"]),
	git(Repo, ["checkout", "master"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"count\ntail\nnoise1\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Noise1"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"count\ntail\nnoise1\nnoise2\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Noise2"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"count\ntail\nnoise1\nnoise2\nnoise3\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Noise3"]),
	git(Repo, ["checkout", "-b", "review"]),
	git(Repo, ["merge", "--no-ff", "--no-gpg-sign", "-m", "Merge", "side"]),
	ok = application:set_env(reverend, repos, [{often, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "often-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on count">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	Branch = get(Config, loc("/branch")),
	assert_note(Branch, <<"n">>, <<"on count">>),
	refute_note(Branch, <<"counter">>, <<"on count">>).

%% One parent deletes the file and the other leaves the line alone.
%% The note stays on that line. A deletion must not tie with it.
follow_kept(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_kept_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_kept_lines(Config, Dir) ->
	Repo = filename:join(Dir, "kept"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"keep\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "side"]),
	ok = file:write_file(filename:join(Repo, "other.txt"), <<"other\n">>),
	git(Repo, ["add", "other.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Side"]),
	Side = rev(Repo),
	git(Repo, ["checkout", "master"]),
	git(Repo, ["rm", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Delete"]),
	Main = rev(Repo),
	git(Repo, ["checkout", "-b", "review"]),
	git(Repo, ["checkout", "side", "--", "f.txt"]),
	Tree = rev_out(git(Repo, ["write-tree"])),
	Merge = rev_out(git(Repo, ["commit-tree", Tree,
		"-p", Main, "-p", Side, "-m", "Merge"])),
	git(Repo, ["reset", "--hard", Merge]),
	ok = application:set_env(reverend, repos, [{kept, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "kept-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on keep">>},
		{<<"return">>, loc(<<"/branch">>)}
	]),
	assert_note(get(Config, loc("/branch")), <<"keep">>, <<"on keep">>),
	assert_note(page(Config, Merge), <<"keep">>, <<"on keep">>).

%% A changed line is drawn once as removed and once as added.
%% The comment sits on the added line. A line that was only
%% removed keeps its comment.
follow_once(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo0 = application:get_env(reverend, repos),
	Comments0 = application:get_env(reverend, comments_file),
	try
		follow_once_lines(Config, Dir)
	after
		restore_env(repos, Repo0),
		restore_env(comments_file, Comments0)
	end.

follow_once_lines(Config, Dir) ->
	Repo = filename:join(Dir, "once"),
	ok = file:make_dir(Repo),
	git(Repo, ["init", "-b", "master"]),
	git(Repo, ["config", "user.email", "test@example.com"]),
	git(Repo, ["config", "user.name", "reverend"]),
	ok = file:write_file(filename:join(Repo, "f.txt"),
		<<"alpha\nbeta\ngone\n">>),
	git(Repo, ["add", "f.txt"]),
	git(Repo, ["commit", "--no-gpg-sign", "-m", "Base"]),
	Base = rev(Repo),
	git(Repo, ["checkout", "-b", "review"]),
	ok = file:write_file(filename:join(Repo, "f.txt"), <<"alpha2\nbeta2\n">>),
	git(Repo, ["commit", "--no-gpg-sign", "-am", "Edit"]),
	Edit = rev(Repo),
	ok = application:set_env(reverend, repos, [{once, Repo}]),
	ok = application:set_env(reverend, comments_file,
		filename:join(Dir, "once-comments")),
	Token = page_token(Config, Base),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"1">>},
		{<<"text">>, <<"on alpha">>},
		{<<"return">>, loc(<<"/commit/", Edit/binary>>)}
	]),
	{ok, {{_, 303, _}, _, _}} = post(Config, [
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Base},
		{<<"path">>, <<"f.txt">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"3">>},
		{<<"text">>, <<"on gone">>},
		{<<"return">>, loc(<<"/commit/", Edit/binary>>)}
	]),
	Body = page(Config, Edit),
	assert_note(Body, <<"alpha2">>, <<"on alpha">>),
	refute_note(Body, <<"alpha">>, <<"on alpha">>),
	assert_note(Body, <<"gone">>, <<"on gone">>).

page(Config, Sha) ->
	get(Config, loc("/commit/" ++ binary_to_list(Sha))).

rev(Repo) ->
	rev_out(git(Repo, ["rev-parse", "HEAD"])).

rev_out(Bin) ->
	string:trim(Bin).

restore_env(Key, undefined) ->
	ok = application:unset_env(reverend, Key);
restore_env(Key, {ok, Value}) ->
	ok = application:set_env(reverend, Key, Value).

assert_note(Body, Line, Note) ->
	{_, _} = binary:match(note_window(Body, Line),
		<<"<p>", Note/binary, "</p>">>).

refute_note(Body, Line, Note) ->
	nomatch = binary:match(note_window(Body, Line),
		<<"<p>", Note/binary, "</p>">>).

note_window(Body, Line) ->
	Marker = <<"<td class=\"code\">", Line/binary, "</td></tr>\n">>,
	{Pos, Len} = binary:match(Body, Marker),
	<<_:Pos/binary, _:Len/binary, After/binary>> = Body,
	{Form, _} = binary:match(After, <<"class=\"comment\"">>),
	binary:part(After, 0, Form).

%% HTTP/1.0 may omit Host. Origin alone must not crash the check.
origin_without_host(Config) ->
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	{comments, Comments} = lists:keyfind(comments, 1, Config),
	Token = page_token(Config, Sha),
	Body = uri_string:compose_query([
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, <<"no host">>},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	Before = filelib:file_size(Comments),
	Resp = raw(Config, [
		"POST /comments HTTP/1.0\r\n",
		"Origin: http://127.0.0.1\r\n",
		"Content-Type: application/x-www-form-urlencoded\r\n",
		"Content-Length: ", integer_to_binary(byte_size(Body)), "\r\n",
		"\r\n",
		Body
	]),
	<<"HTTP/1.1 400", _/binary>> = Resp,
	Before = filelib:file_size(Comments).

%% A public name that points at this process is not this server.
foreign_host(Config) ->
	{port, Port} = lists:keyfind(port, 1, Config),
	{sha, Sha} = lists:keyfind(sha, 1, Config),
	{comments, Comments} = lists:keyfind(comments, 1, Config),
	Token = page_token(Config, Sha),
	Index = raw(Config, [
		"GET / HTTP/1.1\r\n",
		"Host: evil.example:", integer_to_binary(Port), "\r\n",
		"Connection: close\r\n",
		"\r\n"
	]),
	<<"HTTP/1.1 400", _/binary>> = Index,
	nomatch = binary:match(Index, <<"Add g">>),
	Commit = raw(Config, [
		"GET ", loc("/commit/" ++ binary_to_list(Sha)), " HTTP/1.1\r\n",
		"Host: evil.example\r\n",
		"Connection: close\r\n",
		"\r\n"
	]),
	<<"HTTP/1.1 400", _/binary>> = Commit,
	nomatch = binary:match(Commit, <<"name=\"token\"">>),
	Branch = raw(Config, [
		"GET ", loc("/branch"), " HTTP/1.1\r\n",
		"Host: evil.example\r\n",
		"Connection: close\r\n",
		"\r\n"
	]),
	<<"HTTP/1.1 400", _/binary>> = Branch,
	Before = filelib:file_size(Comments),
	Evil = raw(Config, comment_req(<<"evil.example">>, Token, Sha, <<"evil">>)),
	<<"HTTP/1.1 400", _/binary>> = Evil,
	Before = filelib:file_size(Comments),
	Host = <<"localhost:", (integer_to_binary(Port))/binary>>,
	Local = raw(Config, comment_req(Host, Token, Sha, <<"local">>)),
	<<"HTTP/1.1 303", _/binary>> = Local.

bad_commit(Config) ->
	{ok, {{_, 404, _}, _, _}} = request(get, Config, loc("/commit/zzzz")),
	{ok, {{_, 404, _}, _, _}} = request(get, Config, loc("/commit/-not")).

paths(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo = filename:join(Dir, "repo"),
	%% core.quotePath quotes bytes outside ASCII. false leaves them.
	git(Repo, ["config", "core.quotePath", "true"]),
	assert_paths(get(Config, loc("/branch"))),
	git(Repo, ["config", "core.quotePath", "false"]),
	assert_paths(get(Config, loc("/branch"))).

assert_paths(Body) ->
	{_, _} = binary:match(Body, <<"value=\"src/my file.erl\"">>),
	nomatch = binary:match(Body, <<"src/my file.erl\t">>),
	{_, _} = binary:match(Body, <<"<font color=\"#000000\">space</font>">>),
	{_, _} = binary:match(Body, <<"value=\"src/a&quot;b.erl\"">>),
	{_, _} = binary:match(Body, <<"<font color=\"#000000\">quot</font>">>),
	Cafe = unicode:characters_to_binary("src/caf" ++ [233] ++ ".erl"),
	{_, _} = binary:match(Body, <<"value=\"", Cafe/binary, "\"">>),
	nomatch = binary:match(Body, <<"caf\\303">>),
	{_, _} = binary:match(Body, <<"<font color=\"#000000\">cafe</font>">>),
	{_, _} = binary:match(Body,
		<<"value=\"src/old.erl\"/><input type=\"hidden\" name=\"side\" value=\"old\"/><input type=\"hidden\" name=\"line\" value=\"2\"/>">>),
	{_, _} = binary:match(Body, <<"<h2>src/dir b/d.erl</h2>">>),
	{_, _} = binary:match(Body, <<"Renamed from src/dir b/c.erl.">>).

cafe_path(Repo) ->
	filename:join(Repo, "src/caf" ++ [233] ++ ".erl").

page_token(Config, Sha) ->
	token(get(Config, loc("/commit/" ++ binary_to_list(Sha)))).

token(Body) ->
	{Start, Len} = binary:match(Body, <<"name=\"token\" value=\"">>),
	<<_:Start/binary, _:Len/binary, Rest/binary>> = Body,
	[Token, _] = binary:split(Rest, <<"\"">>),
	Token.

assert_private_cache() ->
	Dir = filename:basedir(user_cache, "reverend"),
	{ok, #file_info{mode = Mode}} = file:read_file_info(Dir),
	0 = Mode band 8#077,
	{ok, []} = file:list_dir(Dir).

%% GIT_DIR must not replace the configured repository. diff.noprefix
%% and a suppressed blank context line must not move paths or lines.
git_env(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo = filename:join(Dir, "repo"),
	os:putenv("GIT_DIR", "/no/such/repo/.git"),
	try
		Body = get(Config, "/"),
		{_, _} = binary:match(Body, <<"Add g">>)
	after
		os:unsetenv("GIT_DIR")
	end,
	git(Repo, ["config", "diff.noprefix", "true"]),
	git(Repo, ["config", "diff.suppressBlankEmpty", "true"]),
	Diff = get(Config, loc("/branch")),
	{_, _} = binary:match(Diff, <<"value=\"a/foo.erl\"">>),
	nomatch = binary:match(Diff, <<"value=\"foo.erl\"">>),
	{Start, Len} = binary:match(Diff, <<"<font color=\"#FF6600\">b</font>()">>),
	<<_:Start/binary, _:Len/binary, After/binary>> = Diff,
	{Pos, _} = binary:match(After, <<"name=\"line\" value=\"">>),
	<<_:Pos/binary, "name=\"line\" value=\"", Line:1/binary, _/binary>> = After,
	<<"4">> = Line.

%% The final newline is not a context row. A textconv must not
%% renumber the raw blob.
raw_lines(Config) ->
	{dir, Dir} = lists:keyfind(dir, 1, Config),
	Repo = filename:join(Dir, "repo"),
	Script = filename:join(Dir, "conv.sh"),
	ok = file:write_file(Script,
		<<"#!/bin/sh\nawk '{print} {print \"EXTRA\"}' \"$1\"\n">>),
	ok = file:change_mode(Script, 8#755),
	git(Repo, ["config", "diff.expand.textconv", Script]),
	Diff = get(Config, loc("/branch")),
	{_, _} = binary:match(Diff, <<
		"value=\"z.erl\"/><input type=\"hidden\" name=\"side\" value=\"new\"/>",
		"<input type=\"hidden\" name=\"line\" value=\"2\"/>">>),
	nomatch = binary:match(Diff, <<
		"value=\"z.erl\"/><input type=\"hidden\" name=\"side\" value=\"new\"/>",
		"<input type=\"hidden\" name=\"line\" value=\"3\"/>">>),
	cell_line(Diff, <<"bbb">>, <<"old">>, <<"2">>),
	cell_line(Diff, <<"ddd">>, <<"new">>, <<"4">>).

asciidoc(Config) ->
	Body = get(Config, loc("/branch")),
	{_, _} = binary:match(Body, code(<<"<b><font color=\"#0000FF\">= Title</font></b>">>)),
	{_, _} = binary:match(Body, code(<<"<i><font color=\"#9A1900\">// a comment</font></i>">>)),
	{_, _} = binary:match(Body, code(<<"<b><font color=\"#000080\">include::</font></b>other.asciidoc[]">>)),
	{_, _} = binary:match(Body, code(<<"This is a sentence.">>)),
	{_, _} = binary:match(Body, code(<<"======= no">>)),
	{_, _} = binary:match(Body, code(<<"=notitle">>)).

code(Inner) ->
	<<"<td class=\"code\">", Inner/binary, "</td>">>.

cell_line(Diff, Text, Side, Line) ->
	Marker = <<"<td class=\"code\">", Text/binary, "</td>">>,
	{Start, Len} = binary:match(Diff, Marker),
	<<_:Start/binary, _:Len/binary, After/binary>> = Diff,
	{Pos, _} = binary:match(After, <<"name=\"side\" value=\"">>),
	Expect = <<"name=\"side\" value=\"", Side/binary,
		"\"/><input type=\"hidden\" name=\"line\" value=\"", Line/binary, "\"">>,
	<<_:Pos/binary, Expect:(byte_size(Expect))/binary, _/binary>> = After.

assert_diff(Body) ->
	assert_theme(Body),
	{_, _} = binary:match(Body, <<"<font color=\"#FF0000\">world\"</font>">>),
	nomatch = binary:match(Body, <<"<font color=\"#FF6600\">world</font>">>),
	{_, _} = binary:match(Body, <<"<font color=\"#FF6600\">g</font>()">>),
	nomatch = binary:match(Body, <<"+g">>),
	{_, _} = binary:match(Body, <<"name=\"line\" value=\"6\"">>),
	{_, _} = binary:match(Body, <<"<form hidden class=\"comment\" method=\"post\" action=\"/comments\">">>),
	{_, _} = binary:match(Body, <<"<textarea name=\"text\" rows=\"4\"></textarea>">>),
	{_, _} = binary:match(Body, <<"<div class=\"actions\"><button type=\"submit\">Comment</button><button type=\"button\" class=\"close\">Close</button></div>">>),
	[_, _] = binary:matches(Body, <<"<a class=\"step\" href=\"/\">Back</a>">>),
	nomatch = binary:match(Body, <<"padding-left">>),
	nomatch = binary:match(Body, <<"class=\"home\"">>),
	{_, _} = binary:match(Body, <<"form button {">>),
	{_, _} = binary:match(Body, <<"tr.line">>).

assert_theme(Body) ->
	{_, _} = binary:match(Body, <<"id=\"theme\"">>),
	{_, _} = binary:match(Body, <<"prefers-color-scheme: dark">>),
	{_, _} = binary:match(Body, <<"reverend-theme">>).


%% The suite configures one checkout. Its name is the URL prefix.
name() ->
	{ok, [{Slug, _}]} = application:get_env(reverend, repos),
	atom_to_binary(Slug, utf8).

loc(Path) when is_list(Path) ->
	binary_to_list(loc(list_to_binary(Path)));
loc(Path) when is_binary(Path) ->
	<<$/, (name())/binary, Path/binary>>.

get(Config, Path) ->
	{ok, {{_, 200, _}, _, Body}} = request(get, Config, Path),
	Body.

post(Config, Fields) ->
	request(post, Config, "/comments", uri_string:compose_query(Fields)).

request(Method, Config, Path) ->
	request(Method, Config, Path, <<>>).

request(Method, Config, Path, Body) ->
	{port, Port} = lists:keyfind(port, 1, Config),
	URL = "http://127.0.0.1:" ++ integer_to_list(Port) ++ Path,
	httpc:request(Method, request_args(Method, URL, Body),
		[{autoredirect, false}], [{body_format, binary}]).

request_args(get, URL, _) ->
	{URL, []};
request_args(post, URL, Body) ->
	{URL, [], "application/x-www-form-urlencoded", Body}.

comment_req(Host, Token, Sha, Text) ->
	Body = uri_string:compose_query([
		{<<"project">>, name()},
		{<<"token">>, Token},
		{<<"commit">>, Sha},
		{<<"path">>, <<"src/t.erl">>},
		{<<"side">>, <<"new">>},
		{<<"line">>, <<"6">>},
		{<<"text">>, Text},
		{<<"return">>, loc(<<"/commit/", Sha/binary>>)}
	]),
	[
		"POST /comments HTTP/1.1\r\n",
		"Host: ", Host, "\r\n",
		"Origin: http://", Host, "\r\n",
		"Connection: close\r\n",
		"Content-Type: application/x-www-form-urlencoded\r\n",
		"Content-Length: ", integer_to_binary(byte_size(Body)), "\r\n",
		"\r\n",
		Body
	].

raw(Config, Req) ->
	{port, Port} = lists:keyfind(port, 1, Config),
	{ok, Sock} = gen_tcp:connect({127,0,0,1}, Port,
		[binary, {active, false}]),
	ok = gen_tcp:send(Sock, Req),
	{ok, Resp} = recv_http(Sock),
	ok = gen_tcp:close(Sock),
	Resp.

recv_http(Sock) ->
	recv_http(Sock, <<>>).

recv_http(Sock, Acc) ->
	case gen_tcp:recv(Sock, 0, 5000) of
		{ok, Data} ->
			recv_http(Sock, <<Acc/binary, Data/binary>>);
		{error, closed} ->
			{ok, Acc};
		{error, timeout} when Acc =/= <<>> ->
			{ok, Acc}
	end.

git(Repo, Args) ->
	Port = open_port({spawn_executable, os:find_executable("git")}, [
		{args, ["-C", Repo|Args]},
		binary,
		exit_status,
		use_stdio,
		stderr_to_stdout
	]),
	git_collect(Port, []).

git_collect(Port, Acc) ->
	receive
		{Port, {data, Data}} ->
			git_collect(Port, [Data|Acc]);
		{Port, {exit_status, 0}} ->
			iolist_to_binary(lists:reverse(Acc));
		{Port, {exit_status, Status}} ->
			error({git, Status, iolist_to_binary(lists:reverse(Acc))})
	end.
